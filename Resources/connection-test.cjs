'use strict'

const timeoutError = new Error('timeout')

async function bounded(operation, milliseconds) {
  if (milliseconds <= 0) throw timeoutError
  let timer
  try {
    return await Promise.race([
      operation(),
      new Promise((_, reject) => { timer = setTimeout(() => reject(timeoutError), milliseconds) }),
    ])
  } finally {
    clearTimeout(timer)
  }
}

function confirmed(result) {
  if (result?.isError || result?.content?.length !== 1 || result.content[0].type !== 'text') return false
  const response = JSON.parse(result.content[0].text)
  return response?.status === 'success' && !response.error && response.success !== false && response.ok !== false
}

async function testConnection(client, transport, timeoutMs = 18000, logoutMs = 1500) {
  const deadline = performance.now() + timeoutMs
  const run = operation => bounded(operation, deadline - performance.now())
  const call = name => client.callTool({ name, arguments: {} })
  let stage = '初始化'
  let attempted = false
  let ok = false
  try {
    await run(() => client.connect(transport))
    stage = '工具检查'
    const { tools } = await run(() => client.listTools())
    if (['login', 'logout'].every(name => tools.some(tool => tool.name === name))) {
      stage = 'SAP 登录'
      attempted = true
      ok = confirmed(await run(() => call('login')))
    }
  } catch (error) {
    if (error === timeoutError) stage = '超时'
  } finally {
    // Reserve time for logout and the SDK's bounded stdio shutdown even after a login timeout.
    if (attempted) {
      try {
        const result = await bounded(() => call('logout'), logoutMs)
        if (ok && result?.isError) { ok = false; stage = '注销' }
      } catch {
        if (ok) { ok = false; stage = '注销' }
      }
    }
    try {
      await bounded(() => client.close(), 4300)
    } catch {
      if (ok) { ok = false; stage = '关闭连接' }
    }
  }
  return { ok, stage }
}

async function main() {
  const { SAP_QL_NODE_EXECUTABLE: node, SAP_QL_MCP_SERVER: server, ...env } = process.env
  if (!node || !server) return { ok: false, stage: '配置检查' }
  const { Client } = require('@modelcontextprotocol/sdk/client/index.js')
  const { StdioClientTransport } = require('@modelcontextprotocol/sdk/client/stdio.js')
  const transport = new StdioClientTransport({ command: node, args: [server], env, stderr: 'ignore' })
  const client = new Client({ name: 'SAPQuickLoginConnectionTest', version: '0.7' }, { capabilities: {} })
  return testConnection(client, transport)
}

if (require.main === module) {
  main().catch(() => ({ ok: false, stage: '启动 MCP' })).then(result => {
    process.stdout.write(JSON.stringify(result) + '\n', () => process.exit(result.ok ? 0 : 1))
  })
}
module.exports = { testConnection }
