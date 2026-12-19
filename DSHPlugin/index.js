import { createHash, randomUUID } from 'node:crypto'
import { accessSync, constants, mkdirSync, readFileSync, renameSync, statSync, writeFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'

export const name = '@sap-quick-login/dsh-mcp-sync'
export const inject = ['mcpManager']

const sourceFields = ['host', 'port', 'client', 'user', 'routerHost', 'routerPort']

function readJSON(path, limit) {
  try {
    if (statSync(path).size > limit) throw new Error('Quick Login file is too large')
    return JSON.parse(readFileSync(path, 'utf8'))
  } catch (error) {
    if (error?.code === 'ENOENT') return undefined
    throw error
  }
}

function matchesConnection(key, connection, source) {
  if (!source || !connection?.source || typeof connection.revision !== 'string') return false
  const expectedKey = 'QL_' + createHash('sha256').update(source.id).digest('hex').slice(0, 24)
  return key === expectedKey && /^[0-9a-f-]{36}$/i.test(connection.revision)
    && typeof connection.name === 'string' && /^QL_[A-Z0-9]{1,6}_[0-9]{3}_[a-f0-9]{16}$/.test(connection.name)
    && connection.name.endsWith(expectedKey.slice(-16))
    && connection.language === source.lang && (connection.sid == null || connection.sid === source.sid)
    && (!source.client || source.client === connection.client)
    && sourceFields.every(field => (source[field] ?? '') === connection.source[field])
}

function rowInfo(status, startedAt, awaitingCredential) {
  if (status?.state === 'connected' && status.connectedAt >= startedAt) {
    if (status.toolCount > 2) {
      return { state: 'connected', toolCount: status.toolCount }
    }
    return { state: 'failed', toolCount: status.toolCount, lastError: 'MCP 工具数量不足。' }
  }
  if (awaitingCredential || status?.state === 'waiting-credentials') return { state: 'credential' }
  if (['disabled', 'closed', 'failed'].includes(status?.state)) {
    return { state: 'failed', lastError: 'DSH 未能加载 MCP 服务。' }
  }
  return { state: 'connecting' }
}

function resolveExecutable(home) {
  const candidates = [
    '/Applications/SAP 快捷登录.app/Contents/MacOS/SAPQuickLogin',
    join(home, 'Applications', 'SAP 快捷登录.app', 'Contents', 'MacOS', 'SAPQuickLogin'),
  ]
  for (const candidate of candidates) {
    try {
      accessSync(candidate, constants.X_OK)
      return candidate
    } catch {
      // Try the next install location.
    }
  }
  return undefined
}

export function apply(ctx) {
  const home = homedir()
  const appDirectory = join(home, 'Library', 'Application Support', 'SAPQuickLogin')
  const directory = join(appDirectory, 'DSH-MCP')
  const statusPath = join(directory, 'status.json')
  const statusTemp = join(directory, `status-${randomUUID()}.tmp`)
  const active = new Map()

  ctx.effect(() => {
    mkdirSync(directory, { recursive: true, mode: 0o700 })
    const tick = () => {
      try {
        const executable = resolveExecutable(home)
        const connections = readJSON(join(directory, 'connections.json'), 512 * 1024) ?? {}
        const systems = readJSON(join(appDirectory, 'systems.json'), 2 * 1024 * 1024) ?? []
        const systemsByID = new Map(systems.map(system => [system.id, system]))
        const desired = new Map(Object.entries(connections).filter(([key, connection]) =>
          matchesConnection(key, connection, systemsByID.get(connection?.systemID))))
        for (const [key, entry] of active) {
          if (desired.get(key)?.revision === entry.revision && entry.executable === executable) continue
          entry.dispose()
          active.delete(key)
        }

        const states = new Map(ctx.mcpManager.list().map(({ name, status }) => [name, status]))
        const entries = Object.create(null)
        for (const [key, connection] of desired) {
          const running = active.get(key)
          let info
          if (running) {
            const startup = readJSON(join(directory, `${key}.startup.json`), 4096)
            const awaitingCredential = startup?.revision === connection.revision && startup.state === 'credential'
            info = rowInfo(states.get(connection.name), running.startedAt, awaitingCredential)
          } else {
            try {
              if (!executable) throw new Error('SAP Quick Login app not found')
              const startedAt = Date.now()
              const dispose = ctx.mcpManager.register(connection.name, {
                transport: 'stdio',
                command: executable,
                args: ['--serve-dsh-mcp', key, connection.revision],
                startupTimeoutMs: 30_000,
                toolCallTimeoutMs: 180_000,
                reconnect: { maxAttempts: 1 },
              })
              active.set(key, { revision: connection.revision, startedAt, dispose, executable })
              info = { state: 'connecting' }
            } catch {
              info = { state: 'failed', lastError: '无法启动 SAP 快捷登录 MCP 进程。' }
            }
          }
          entries[key] = {
            revision: connection.revision,
            state: info.state,
            ...(info.toolCount !== undefined ? { toolCount: info.toolCount } : {}),
            ...(info.lastError ? { lastError: info.lastError } : {}),
          }
        }
        writeFileSync(statusTemp, JSON.stringify({ plugin: 2, updatedAt: Date.now() / 1000, entries }), { mode: 0o600 })
        renameSync(statusTemp, statusPath)
      } catch {
        // An unreadable snapshot must not replace the current registrations.
        // The app expires the last published status until the next good read.
      }
    }
    const interval = setInterval(tick, 1_000)
    tick()
    return () => {
      clearInterval(interval)
      for (const entry of active.values()) entry.dispose()
    }
  }, 'SAP Quick Login MCP registrations')
}
