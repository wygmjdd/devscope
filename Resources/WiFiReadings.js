// Only labeled, rendered values leave the isolated WebKit world.
(() => {
    const visible = element => {
        if (!element || !element.getClientRects().length) return false
        if (element.checkVisibility)
            return element.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })
        for (let parent = element; parent; parent = parent.parentElement) {
            const style = getComputedStyle(parent)
            if (style.visibility !== 'visible' || style.opacity === '0') return false
        }
        return true
    }
    if (Array.from(document.querySelectorAll('input[type="password"],input[autocomplete="current-password"]')).some(visible))
        return JSON.stringify({ login: true, metrics: {} })

    const controls = 'input,select,textarea,button,[contenteditable],[hidden],[aria-hidden="true"],script,style,template,noscript'
    const skip = 'form,' + controls
    const text = element => {
        if (!element || element.tagName === 'TABLE' || element.closest(skip) || element.querySelector(skip) || !visible(element)) return ''
        for (const child of element.querySelectorAll('*')) if (!visible(child)) return ''
        return element.innerText.trim().replace(/\s+/g, ' ')
    }
    const metrics = {}
    const data = { login: false, metrics }
    const amount = /^\d{1,9}(?:\.\d{1,3})?\s*(?:[kmgt]i?b|[kmgt]|b|字节)$/i
    const rate = /^\d{1,9}(?:\.\d{1,3})?\s*[kmgt]?i?b(?:ps|\/s|\/秒)$/i
    const percent = /^(?:100|[0-9]{1,2})\s*%$/
    const count = /^(\d{1,3})(?:\s*\/\s*\d{1,3})?\s*(?:台|个|人|条)?$/
    const online = /^(?:(?:已连接|连接|联网|在线)设备(?:数|数量|列表)?|连接数|在线用户数|客户端数量|connected (?:devices|clients))$/i
    const rules = [
        ['battery', /^(?:电池电量|剩余电量|电量|电池|battery(?: level)?)$/i, percent],
        ['signal', /^(?:蜂窝信号|网络信号|信号强度|信号|RSRP|RSSI|signal(?: strength)?)$/i,
            /^(?:-\d{1,3}(?:\.\d+)?\s*dBm|[0-5]\s*格|[0-5]\s*\/\s*5|(?:100|\d{1,2})\s*%|很好|极好|很强|很差|弱|差|一般|良好|强|无信号)$/i],
        ['carrier', /^(?:网络运营商|运营商|服务商|operator|carrier)$/i,
            /^(?:中国(?:移动|联通|电信|广电)|移动|联通|电信|广电|CMCC|CUCC|CTCC|CBN|China (?:Mobile|Unicom|Telecom|Broadnet))$/i],
        ['network', /^(?:网络类型|网络制式|当前网络|网络模式|network (?:type|mode))$/i,
            /^(?:(?:[2-5]G|(?:TD-|TDD-|FDD-)?LTE|NR|WCDMA|GSM|EDGE|HSPA|UMTS)\+?)(?:[ /-](?:LTE|NR|NSA|SA|TDD|FDD))?$/i],
        ['state', /^(?:联网状态|网络状态|连接状态|connection status)$/i,
            /^(?:已连接|已联网|已断开|未连接|未联网|已连接网络|连接中|无网络|在线|离线|未插卡|connected|disconnected)$/i],
        ['used', /^(?:已用流量|已使用流量|本月已用(?:流量)?|本月流量|当月已用|月累计流量|流量已用|used data|data used)$/i, amount],
        ['remaining', /^(?:剩余流量|套餐剩余(?:流量)?|本月剩余(?:流量)?|可用流量|流量剩余|remaining data|data left)$/i, amount],
        ['down', /^(?:(?:当前|实时)?(?:下载|下行)(?:速率|速度|网速)?|download(?: speed)?|downlink)$/i, rate],
        ['up', /^(?:(?:当前|实时)?(?:上传|上行)(?:速率|速度|网速)?|upload(?: speed)?|uplink)$/i, rate],
        ['online', online, count],
        ['sms', /^(?:未读短信(?:数)?|短信未读|unread (?:SMS|messages))$/i, count]
    ]
    for (const el of document.querySelectorAll('th,td,dt,span,label,strong,b,p,li,div,h2,h3,h4,small,caption')) {
        if (el.childElementCount > 1 || el.firstChild?.nodeType !== Node.TEXT_NODE || el.closest(skip) || !visible(el)) continue
        const label = el.firstChild.data.trim()
        if (!label || label.length > 64) continue
        const normalized = label.replace(/\s*[(（](\d{1,3})[)）]$/, '：$1')
        const parts = normalized.split(/[:：]/.test(normalized) ? /\s*[:：]\s*/ : /\s+(?=[-\d])/)
        const rule = rules.find(([, re]) => re.test(parts[0]))
        if (!rule || parts.length > 2) continue
        const [key, , pattern] = rule
        const next = el.firstElementChild || el.nextElementSibling ||
            (el.parentElement.childElementCount === 1 ? el.parentElement.nextElementSibling :
                el.parentElement.childElementCount === 2 && el.previousElementSibling)
        const value = parts[1] || text(next)
        const match = pattern.exec(value)
        if (match) metrics[key] = pattern === count ? String(Number(match[1])) : match[0]
    }

    // MF20 status cards are links. One card can span several labels, line breaks and nested values.
    const links = Array.from(document.querySelectorAll('a,[role="link"],[role="tab"]'))
        .filter(link => !link.closest(controls) && !link.querySelector('textarea,select,[contenteditable]') && visible(link))
    data.hasPanel = links.some(link => link.innerText.replace(/\s/g, '') === '面板接口区')
    if (data.hasPanel && links.some(link => /网关状态信息|网络运营商|设备的电池电量/.test(link.innerText))) {
        const fields = [
            ['battery', /设备的电池电量:?(100|\d{1,2})%/, m => m[1] + '%'],
            ['charging', /设备的电池充电状态:?(未充电|充电中|正在充电|已充满|已充电|充电)/],
            ['signal', /信号强度:?(?:\d{1,3}asu)?(-\d{1,3})dbm/i, m => m[1] + ' dBm'],
            ['mobile', /网络数据连接:?(启用|禁用|已连接|未连接|断开)/],
            ['carrier', /网络运营商:?(中国(?:移动|联通|电信|广电)|CMCC|CUCC|CTCC|CBN)/i],
            ['network', /网络模式:?((?:TD-|FDD-|TDD-)?LTE\+?|[2-5]G\+?|NR|WCDMA|GSM|EDGE|HSPA|UMTS)/i],
            ['band', /Band:(\d{1,3})(?!\d)/i, m => 'Band ' + m[1]],
            ['online', /连接设备:?(\d{1,3})(?!\d)/],
            ['uptime', /设备的运行时间:?(\d{1,5})天(\d{1,2})小时(\d{1,2})分(\d{1,2})秒/,
                m => +m[1] ? m[1] + ' 天 ' + m[2] + ' 小时' : m[2] + ' 小时 ' + m[3] + ' 分']
        ]
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
        let tail = ''
        while (walker.nextNode()) {
            const node = walker.currentNode
            if (node.parentElement.closest(controls) || !visible(node.parentElement)) continue
            const part = node.data.replace(/[\s\u200B]/g, '').replace(/：/g, ':')
            if (!part) continue
            const segment = tail + part
            for (const [key, pattern, format] of fields) {
                const match = pattern.exec(segment)
                if (match) metrics[key] = format ? format(match) : match[1]
            }
            tail = segment.slice(-48)
        }
    }

    // Use only the displayed client table. Never enumerate the LAN.
    for (const table of document.querySelectorAll('table')) {
        if (!visible(table) || !table.rows.length || table.closest(skip)) continue
        const headers = Array.from(table.rows[0].cells, text)
        const name = headers.findIndex(h => /^(设备名(?:称)?|主机名|终端名称|客户端名称|device name|host ?name)$/i.test(h))
        const ip = headers.findIndex(h => /^(?:设备)?IP(?:\s*地址| address)?$/i.test(h))
        const status = headers.findIndex(h => /^(?:连接状态|在线状态|状态|status|connection status)$/i.test(h))
        if (name < 0 || ip < 0) continue
        const title = text(table.caption || table.previousElementSibling).replace(/\s*[(（]\d{1,3}[)）]$/, '')
        if (status < 0 && !online.test(title)) continue
        const clients = []
        for (const row of Array.from(table.rows).slice(1, 101)) {
            if (!visible(row)) continue
            if (status >= 0 && !/^(?:在线|已连接|online|connected)$/i.test(text(row.cells[status]))) continue
            const address = text(row.cells[ip])
            if (!/^(?:192\.168|10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01]))\.\d{1,3}\.\d{1,3}$/.test(address) ||
                address.split('.').some(part => Number(part) > 255)) continue
            const device = text(row.cells[name])
            clients.push({ name: /^[\p{L}\p{N} ._()’'-]{1,48}$/u.test(device) ? device : '未命名设备', address })
        }
        data.clients = clients
        break
    }
    return JSON.stringify(data)
})()
