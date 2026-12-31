'use strict'

// Run from the mobile project. No GUI, persistent account store or on-disk database.
const { once } = require('node:events')
const { readFileSync, readdirSync } = require('node:fs')
const { resolve, join } = require('node:path')
const { DatabaseSync } = require('node:sqlite')
const { createRequire } = require('node:module')
const { setTimeout: wait } = require('node:timers/promises')
const assert = require('node:assert/strict')

// stdin contains a single JSON request with ephemeral local test credentials.
// Do not forward logs from the desktop runtime, transport or DB to the test runner.
for (const level of ['log', 'warn', 'error', 'info', 'debug']) console[level] = () => {}
process.on('uncaughtException', fail)
process.on('unhandledRejection', fail)

let stage = 'desktop bootstrap'
const root = resolve(process.env.LINYU_CLIENT_PATH || '../linyu-client')
const client = createRequire(join(root, 'package.json'))
const pinia = client('pinia')
const ts = client('typescript')
function socketProvider() {
  try {
    return client('ws')
  } catch {
    const modules = join(root, 'node_modules/.pnpm')
    const version = readdirSync(modules).find(name => /^ws@8\./.test(name))
    assert(version, 'Install desktop dependencies first')
    return require(join(modules, version, 'node_modules/ws'))
  }
}
const Socket = socketProvider()
const origin = 'http://127.0.0.1:29876'
const check = process.argv.includes('--check')
let heartbeat = false
const pushes = new Map()
const acks = new Set()
const transport = {
  async connect(url, { headers }) {
    assert(!check)
    assert.equal(new URL(url).origin, origin.replace('http:', 'ws:'))
    assert.equal(headers.device, 'desktop')
    const socket = new Socket(url, { headers, followRedirects: false })
    await once(socket, 'open')
    socket.on('error', fail)
    return {
      addListener(listener) {
        const read = raw => {
          const data = raw.toString()
          const frame = JSON.parse(data)
          if (frame.route === 'heartbeat') heartbeat = true
          if (frame.route === 'server') pushes.set(frame.seqId, frame.data.content)
          listener({ type: 'Text', data })
        }
        socket.on('message', read)
        return () => socket.off('message', read)
      },
      async send(text) {
        const request = JSON.parse(text)
        await new Promise((done, reject) => socket.send(text, err => err ? reject(err) : done()))
        if (request.route === 'ack') acks.add(request.seqId)
      },
      async disconnect() { socket.close() }
    }
  }
}

const user = { authInfo: { userId: '', token: '' } }
const db = new DatabaseSync(':memory:')
const sql = {
  async execute(query, args) {
    if (!args) return db.exec(query)
    return { rowsAffected: db.prepare(query).run(...args).changes }
  },
  async select(query, args = []) { return db.prepare(query).all(...args) }
}
const deps = {
  pinia,
  './connection': { getDb: async () => sql },
  '@/api': {},
  '@/stores/user/user': { useUserStore: () => user },
  '@/stores/chat/chat': {},
  '@/stores/app/systemSetting': { useSystemSettingStore: () => ({ network: { serviceUrl: origin }, preferences: { lang: 'zh' } }) },
  '@/services/i18n': { global: { t: key => key } },
  '@tauri-apps/plugin-http': {
    fetch(url, opts) {
      assert(!check)
      assert.equal(new URL(url).origin, origin)
      // The gateway assigns the desktop session from Tauri's native HTTP user agent.
      const headers = { 'User-Agent': 'tauri-plugin-http/2.5.7', ...opts.headers }
      return fetch(url, { ...opts, headers, redirect: 'error' })
    }
  },
  '@tauri-apps/plugin-websocket': transport,
  '@tauri-apps/api/app': {},
  '@tauri-apps/plugin-os': { platform: () => 'windows' },
  '@tauri-apps/api/event': { emit: async () => {} },
  '@/constants/event': {},
  '@/stores/message/messageRemind': { useMessageRemindStore: () => ({ pushFromMessage() {} }) },
  '@/stores/app/homeNavBadge': { useHomeNavBadgeStore: () => ({ async refreshContactsBadges() {} }) },
  '@/services/avCallWs': {},
  '@/router': { currentRoute: { value: { path: '/home/message' } } },
  '@/utils/desktop/window': { closeChatSessionWindow: async () => {} },
  '@/stores/chat/chatDetached': { useChatDetachedStore: () => ({ isDetached: () => false, attach() {} }) }
}
function load(path, globals = {}) {
  const source = readFileSync(join(root, 'src', path + '.ts'), 'utf8')
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true }
  })
  const exports = deps['@/' + path] ??= {}
  function link(id) {
    if (id in deps) return deps[id]
    if (id.startsWith('./') && path === 'db/index') return {}
    throw new Error('Unexpected import ' + id + ' in ' + path)
  }
  new Function('require', 'exports', ...Object.keys(globals), outputText)(link, exports, ...Object.values(globals))
  return exports
}

// Only exit a stage once the desktop store has changed from a real push.
// In particular, never poll the HTTP list API to make a missing event pass.
async function until(label, predicate) {
  stage = label
  const deadline = Date.now() + 4500
  while (!predicate()) {
    if (Date.now() > deadline) throw new Error('timeout')
    await wait(20)
  }
}

function signal(value) {
  process.stdout.write(value + '\n')
}

async function lifecycle({ peerId }, contacts, apply) {
  stage = 'desktop friend request'
  assert.equal((await apply.addFriend({ peerId, applySource: 'search', describe: '桌面好友申请' })).code, 0)
  const friend = () => contacts.friendList.some(p => p.peerId === peerId)
  await until('desktop accepted friend', friend)
  signal('FRIEND')
  await until('desktop first join', () => contacts.groupList.length === 1)
  const groupId = contacts.groupList[0].peerId
  signal('JOIN ' + groupId)
  await until('desktop removal', () => contacts.groupList.length === 0)
  signal('REMOVED')
  await until('desktop rejoin', () => contacts.groupList.some(g => g.peerId === groupId))
  signal('REJOIN')
  await until('desktop dissolve', () => contacts.groupList.length === 0)
  signal('DISSOLVED')
  await until('desktop friend deleted on phone', () => !friend())
}

async function chatState({ sessionId }, chat, api) {
  stage = 'desktop initial unread'
  await chat.loadList()
  const row = () => chat.chatList.find(c => c.sessionId === sessionId)
  assert.equal(row()?.unreadNum, 1)
  signal('READY')
  await until('read on mobile', () => row()?.unreadNum === 0)
  signal('READ')
  await until('pin and mute on mobile', () => row()?.peerIsTop && row()?.peerIsMute)
  signal('PINNED')
  await until('new incoming message before desktop read', () => row()?.unreadNum === 1)
  const chatId = row().id
  stage = 'desktop mark read, unpin and unmute'
  assert.equal((await api.markRead({ chatId, lastReadId: row().lastMsgContent.id })).code, 0)
  assert.equal((await api.top({ chatId, isTop: false })).code, 0)
  assert.equal((await api.mute({ chatId, isMute: false })).code, 0)
  signal('RESET')
  await until('desktop removal after swipe', () => !row())
  signal('HIDDEN')
  await until('desktop receives after swipe', () => row()?.lastMsgContent?.content?.text === '再次来信')
  assert.notEqual(row().id, chatId)
}

// Only exchange message metadata. Never fetch media from outside this fixture.
async function attachments({ sessionId, peerId }, api, message, store, sending) {
  const payloads = {
    cloud_share: { files: [
      { shareName: '项目.1', spaceFileId: '5', isDir: true, fileType: 'folder', fileSize: 0 },
      { shareName: '日报', spaceFileId: '6', isDir: false, fileType: 'pdf', fileSize: 12345 }
    ] },
    file: { fileName: '报告', fileType: 'application/pdf', fileUrl: origin + '/test/report', fileSize: 987 }
  }
  for (const [msgType, content] of Object.entries(payloads)) {
    stage = 'desktop send ' + msgType
    const local = message.createLocalMessage(msgType, content, user.authInfo.userId, peerId, 'user')
    local.sessionId = sessionId
    sending.addMessage(peerId, local)
    const res = await api.sendMsg({ sessionId, clientMsgId: local.id, msgType, content })
    assert.equal(res.code, 0)
    assert(message.matchesLocalSend(local, res.data))
    await store.replaceLocalWithServer(local.id, res.data)
    sending.removeMessage(peerId, local.id)
  }
  signal('MEDIA')
  for (const [msgType, content] of Object.entries(payloads)) {
    await until('desktop receive forwarded ' + msgType, () => [...acks].some(seq => {
      const m = pushes.get(seq)
      return m?.sessionId === sessionId && m.fromId === peerId && m.msgType === msgType
    }))
    const { records } = await store.loadMessagesFromDb(sessionId, 1, 100)
    const replies = records.filter(m => m.fromId === peerId && m.msgType === msgType)
    assert.equal(replies.length, 1)
    assert.deepEqual(replies[0].content, content)
  }
}

async function approvals({ peerId, groupId }, contacts, apply) {
  const badges = load('api/basic/userbadge')
  const notices = load('api/basic/notice')
  async function count() {
    const response = await badges.list()
    assert.equal(response.code, 0)
    return response.data.find(r => r.badgeCode === 'group-notion').unreadCount
  }
  await notices.listGroup()
  assert.equal(await count(), 0)
  let previous
  for (const decision of ['reject', 'agreeGroup']) {
    const revision = contacts.groupNoticeRevision
    signal('READY ' + decision)
    await until('desktop receives group request', () => contacts.groupNoticeRevision > revision &&
      [...pushes.values()].some(m => m?.type === 'group' && m.peerId === groupId && m.userId === peerId && m.id !== previous))
    stage = 'desktop request badge ' + decision
    assert.equal(await count(), 1)
    const { data } = await apply.groupList()
    const pending = data.filter(r => r.peerId === groupId && r.userId === peerId && r.status === 'wait')
    assert.equal(pending.length, 1)
    assert.equal(await count(), 0)
    previous = pending[0].id
    stage = 'desktop ' + decision
    const response = await apply[decision]({ applyId: previous })
    assert.equal(response.code, 0)
  }
}

async function main() {
  pinia.setActivePinia(pinia.createPinia())
  load('constants/network')
  load('utils/network/http')
  load('utils/app/version', { __APP_VERSION_CODE__: client('./package.json').versionCode })
  const auth = load('api/auth/auth')
  const api = deps['@/api'].messageApi = load('api/basic/message')
  deps['@/api'].chatApi = load('api/basic/chat')
  deps['@/api'].contactsApi = load('api/basic/contacts')
  const apply = deps['@/api'].applyApi = load('api/basic/apply')
  load('constants/common')
  load('stores/user/peerInfo')
  load('utils/common/time')
  const message = load('utils/message/messageSend')
  load('utils/message/messageLocalExt')
  load('db/message')
  await load('db/index').initDatabase()
  const sending = load('stores/message/sendingMessages').useSendingMessagesStore()
  const store = load('stores/message/messageDb').useMessageDbStore()
  const chat = load('stores/chat/chat').useChatStore()
  const contacts = load('stores/user/contacts').useContactsStore()
  load('stores/chat/websocket').useWebSocketStore()
  const ws = load('utils/network/websocket')
  if (check) return 'bootstrap'

  const input = require('node:readline').createInterface({ input: process.stdin })
  const [line] = await once(input, 'line')
  input.close()
  const request = JSON.parse(line)
  const {
    account, password, peerId, type, sessionId, offline, mentionPeer,
    incoming = '手机到桌面 🚀', reply = '桌面到手机 🌿'
  } = request
  assert(account && password && peerId && (sessionId || type === 'lifecycle' || type === 'approvals'))
  stage = 'desktop auth'
  const login = await auth.accountLogin({ account, password })
  assert.equal(login.code, 0)
  user.authInfo = login.data
  assert(user.authInfo.token && user.authInfo.userId)
  stage = 'desktop WS heartbeat'
  // Exercise the desktop's actual signalling handler up to the native Tauri
  // window boundary. No peer or session IDs are written to the test log.
  const ended = []
  if (type === 'call-end') {
    load('constants/event')
    load('constants/window')
    deps['@/stores/app/avCall'] = {}
    deps['@/utils/desktop/window'].closeCallInviteWindow = async () => {}
    deps['@tauri-apps/api/event'].emitTo = async (target, event, payload) => {
      if (target === 'call' && event === 'call:remote-hangup') ended.push(payload.sessionId)
    }
    load('services/avCallWs')
  }
  await ws.connectWebSocket()
  while (!heartbeat) await wait(10)
  if (type === 'call-end') {
    signal('READY')
    await until('desktop remote hangup', () => ended.includes(sessionId))
    await ws.disconnectWebSocket()
    assert.deepEqual(ended, [sessionId])
    return type
  }
  if (['lifecycle', 'chat-state', 'attachments', 'approvals'].includes(type)) {
    if (type === 'lifecycle') await lifecycle(request, contacts, apply)
    else if (type === 'approvals') await approvals(request, contacts, apply)
    else if (type === 'attachments') await attachments(request, api, message, store, sending)
    else await chatState(request, chat, deps['@/api'].chatApi)
    await ws.disconnectWebSocket()
    return type
  }
  assert(['group', 'user'].includes(type))
  const history = async () => (await store.loadMessagesFromDb(sessionId, 1, 100)).records
  if (offline) {
    stage = 'desktop offline history'
    const result = await store.syncMessagesFromCloud(sessionId)
    assert(result.complete)
    assert.equal((await history()).filter(m => m.content?.text === offline).length, 1)
  }
  stage = 'desktop WS receive + ACK'
  process.stdout.write('READY\n')
  let received
  while (!received) {
    await wait(10)
    received = [...acks].map(seq => pushes.get(seq)).find(msg => msg?.sessionId === sessionId && msg.content?.text === incoming)
  }
  assert.equal((await history()).filter(m => m.id === received.id && m.content.text === incoming).length, 1)
  stage = 'desktop reply'
  const local = message.createLocalMessageFromUnit({ msgType: 'text', content: { text: reply } }, user.authInfo.userId, peerId, type, true)
  local.sessionId = sessionId
  sending.addMessage(peerId, local)
  if (mentionPeer) {
    assert.equal(type, 'group')
    assert.equal(mentionPeer, received.fromId)
  }
  const res = await api.sendMsg({
    sessionId, clientMsgId: local.id, msgType: local.msgType,
    content: local.content, isShowTime: true, quoteMsgId: received.id,
    ...(mentionPeer ? { mentions: [{ id: mentionPeer, mentionType: 'user' }] } : {})
  })
  assert.equal(res.code, 0)
  assert(message.matchesLocalSend(local, res.data))
  if (mentionPeer) assert.deepEqual(res.data.content.mentions, [{ id: mentionPeer, mentionType: 'user' }])
  await store.replaceLocalWithServer(local.id, res.data)
  sending.removeMessage(peerId, local.id)
  stage = 'desktop sync + dedup'
  const sync = await store.syncMessagesFromCloud(sessionId)
  assert(sync.complete)
  const rows = await history()
  if (offline) assert.equal(rows.filter(m => m.content?.text === offline).length, 1)
  assert.equal(rows.filter(m => m.id === received.id).length, 1)
  assert.equal(rows.filter(m => m.clientMsgId === local.id && m.content.text === reply).length, 1)
  await ws.disconnectWebSocket()
  return type + ' WS + ACK + SQLite + send + sync'
}
function fail(error) {
  const issue = error?.name === 'AssertionError' ? 'assertion failed'
    : error?.message === 'timeout' ? 'timeout'
    : error?.code === 'MODULE_NOT_FOUND' ? 'desktop dependency unavailable'
    : 'failed'
  process.stderr.write('Desktop bridge ' + stage + ': ' + issue + '\n')
  process.exit(1)
}
setTimeout(() => fail(new Error('timeout')), 30000)
main().then(result => process.stdout.write('PASS ' + result + '\n', () => process.exit(0)), fail)
