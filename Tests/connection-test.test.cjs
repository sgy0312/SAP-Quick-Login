'use strict'

const secret = 'SENSITIVE_MOCK_ONLY'
const text = value => ({ content: [{ type: 'text', text: value }] })
const success = text('{"status":"success","result":null}')

// The stdio test starts this file as its own local fixture, never a configured SAP server.
if (process.env.QL_MOCK_STDIO === '1') {
  const reader = require('node:readline').createInterface({ input: process.stdin })
  reader.on('line', line => {
    const { method, id, params } = JSON.parse(line)
    if (id === undefined) return
    let result
    if (method === 'initialize') {
      result = { protocolVersion: params.protocolVersion, capabilities: { tools: {} }, serverInfo: { name: 'fixture', version: '1' } }
    } else if (method === 'tools/list') {
      result = { tools: ['login', 'logout'].map(name => ({ name, inputSchema: { type: 'object' } })) }
    } else if (method === 'tools/call') {
      process.stderr.write(secret.repeat(10000))
      result = params.name === 'login' && process.env.QL_MOCK_FAIL ? { ...text(secret), isError: true } : success
    } else return
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id, result }) + '\n')
  })
} else {
  const test = require('node:test')
  const assert = require('node:assert/strict')
  const { spawnSync } = require('node:child_process')
  const path = require('node:path')
  const script = path.resolve(__dirname, '../Resources/connection-test.cjs')
  const { testConnection } = require(script)
  const pause = () => new Promise(resolve => setImmediate(resolve))
  const hang = () => new Promise(() => {})

  async function simulate(login, logout = () => success, overrides = {}) {
    const events = []
    const client = {
      async connect() {},
      async listTools() { return { tools: [{ name: 'login' }, { name: 'logout' }] } },
      async callTool({ name }) {
        await pause()
        events.push(name)
        return name === 'login' ? login() : logout()
      },
      async close() { await pause(); events.push('close') },
      ...overrides,
    }
    const result = await testConnection(client, {}, 100, 100)
    assert.ok(!JSON.stringify(result).includes(secret))
    assert.deepEqual(events, overrides.listTools ? ['close'] : ['login', 'logout', 'close'])
    return result
  }

  test('only explicit login success passes, cleanup completes before the result', async () => {
    assert.deepEqual(await simulate(() => success), { ok: true, stage: 'SAP 登录' })
    for (const value of [undefined, {}, text(''), text(secret), text('null'), text('{}'), text('{"status":"failed"}'),
      { ...success, isError: true }, text('{"status":"success","error":"bad"}'), text('{"status":"success","ok":false}'),
      { content: [...success.content, ...text(secret).content] }]) {
      assert.equal((await simulate(() => value)).ok, false)
    }
    assert.equal((await simulate(() => { throw Error(secret) })).ok, false)
  })
  test('missing logout prevents login', async () => {
    assert.deepEqual(await simulate(null, null, { listTools: async () => ({ tools: [{ name: 'login' }] }) }), { ok: false, stage: '工具检查' })
  })
  test('login and logout timeouts still close the client', async () => {
    assert.deepEqual(await simulate(hang), { ok: false, stage: '超时' })
    assert.deepEqual(await simulate(() => success, hang), { ok: false, stage: '注销' })
  })
  test('real SDK over mock stdio suppresses noisy stderr and private tool errors', () => {
    for (const fail of ['', '1']) {
      const result = spawnSync(process.execPath, [script], {
        env: { PATH: process.env.PATH, NODE_PATH: process.env.NODE_PATH || path.join(require('node:os').homedir(), '.dsh/mcp/abap-adt-mcp/node_modules'),
          SAP_QL_NODE_EXECUTABLE: process.execPath, SAP_QL_MCP_SERVER: __filename, QL_MOCK_STDIO: '1', QL_MOCK_FAIL: fail },
        timeout: 8000, encoding: 'utf8',
      })
      assert.equal(result.status, fail ? 1 : 0)
      assert.equal(result.stderr, '')
      assert.deepEqual(JSON.parse(result.stdout), { ok: !fail, stage: 'SAP 登录' })
    }
  })
}
