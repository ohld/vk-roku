' VK Видео for Roku. Layout follows the official VK Video Android TV app: dark #0A0A0A, 16:9 cards.
' Optional relay (relay.py, URL baked in by deploy.sh): when set, all VK API and video traffic goes through it,
' because VK video URLs are bound to the IP that called the API. Empty relay = direct connections.
sub init()
    m.reg = CreateObject("roRegistrySection", "vk")
    m.resumes = []
    saved = m.reg.Read("resume")
    if saved <> "" then m.resumes = ParseJson(saved)
    if type(m.resumes) <> "roArray" then m.resumes = []
    m.token = m.reg.Read("token")      ' official VK Android token: catalog For you / Trending
    m.stoken = m.reg.Read("stoken")    ' legacy launch-token support
    m.webToken = m.reg.Read("web_token")
    m.webExpires = m.reg.Read("web_expired_at").toInt()
    m.relay = relayDefault()
    m.sections = ["PUldVA8AR0RzSVNUQUYOCCIYS1oXDUlcdxY", "PUldVA8AR0RzSVNURVsbEyoKGylBRg4IIhhLWhcNSVx3Fg", "PUlQVA8GR0R3W0tMF1wCFTIEGw9qQgICIwQaVBkWU0R8WV5PBAJdUnRSRVQAFlFEKxJLWhcASVxyR0tHABZRVzs"]   ' For you, Trends, History ("Show all" of the history block on vkvideo.ru/history; paginates)
    m.rows = m.top.findNode("rows")
    m.status = m.top.findNode("status")
    m.video = m.top.findNode("video")
    m.underline = m.top.findNode("underline")
    m.tabLabels = m.top.findNode("tabs").getChildren(-1, 0)
    m.spaces = CreateObject("roRegex", "\s+", "")
    m.rows.observeField("rowItemSelected", "onPick")
    m.rows.observeField("rowItemFocused", "onRowFocus")
    m.skel = m.top.findNode("skel")
    m.sskel = m.top.findNode("sskel")
    m.pulse = m.top.findNode("pulse")
    drawSkel(m.skel, 3)
    drawSkel(m.sskel, 2)
    m.searchG = m.top.findNode("search")
    m.kb = m.top.findNode("kb")
    m.srows = m.top.findNode("srows")
    m.shint = m.top.findNode("shint")
    m.queryLbl = m.top.findNode("query")
    m.searchTimer = m.top.findNode("searchTimer")
    m.autoSearchTimer = m.top.findNode("autoSearchTimer")
    m.srows.observeField("rowItemSelected", "onPick")
    m.recent = m.top.findNode("recent")
    m.recent.observeField("itemSelected", "onRecent")
    m.kb.observeField("itemSelected", "onKey")
    m.searchTimer.observeField("fire", "loadSuggestions")
    m.autoSearchTimer.observeField("fire", "autoSearch")
    m.searchFocus = false
    m.searching = false
    m.searchCalm = 0
    m.pendingSearch = ""
    m.q = ""
    m.lang = "ru"
    fillKb()
    m.list = m.rows
    m.video.observeField("state", "onVideoState")
    m.video.observeField("position", "onPos")
    m.osd = m.top.findNode("osd")
    m.osdTimer = m.top.findNode("osdTimer")
    m.seekTimer = m.top.findNode("seekTimer")
    m.holdTimer = m.top.findNode("holdTimer")
    m.osdTimer.observeField("fire", "hideOsd")
    m.seekTimer.observeField("fire", "commitSeek")
    m.holdTimer.observeField("fire", "onHold")
    m.target = -1
    m.holdDir = 0
    m.tab = 0
    toTabs()            ' keys work while the first page loads
    m.autoGrid = true   ' ...then focus drops into the grid unless the user already moved
    initLogin()
    if m.token = "" then showLogin() else loadApp()
end sub

' 2 rows of placeholder cards with the VideoItem geometry
sub drawSkel(g, cols)
    for i = 0 to cols * 2 - 1
        x = (i mod cols) * 624
        y = Int(i / cols) * 462
        for each r in [[0, 0, 608, 342], [0, 368, 460, 20], [0, 396, 300, 20], [0, 426, 200, 16]]
            b = g.createChild("Rectangle")
            b.translation = [x + r[0], y + r[1]]
            b.width = r[2]
            b.height = r[3]
            b.color = "0x19191AFF"
        end for
    end for
end sub

sub setLoading(g, on)
    g.visible = on
    if m.skel.visible or m.sskel.visible then m.pulse.control = "start" else m.pulse.control = "stop"
end sub

sub onTokens()
    t = m.top.tokens
    if t.token <> invalid then
        m.token = t.token
        m.reg.Write("token", t.token)
    end if
    if t.stoken <> invalid then
        m.stoken = t.stoken
        m.reg.Write("stoken", t.stoken)
    end if
    m.reg.Flush()
    if m.token = "" then showLogin() else loadApp()
end sub

sub paintTabs()
    for i = 0 to m.tabLabels.count() - 1
        c = "0x6F7378FF"
        if i = m.tab then
            c = "0xE1E3E6FF"
            if m.inTabs then c = "0xFFFFFFFF"
        end if
        m.tabLabels[i].color = c
    end for
    l = m.tabLabels[m.tab]
    m.underline.translation = [32 + l.translation[0], 100]
    m.underline.width = l.boundingRect().width
    if m.inTabs then m.underline.color = "0x0077FFFF" else m.underline.color = "0x0077FF80"
end sub

' focus the tab bar (also the safe landing spot after errors / empty results)
sub toTabs()
    m.searchFocus = false
    m.inTabs = true
    paintTabs()
    m.top.findNode("tabs").setFocus(true)   ' Scene.setFocus leaves focus on the child
end sub

' message instead of the grid; focus goes to tabs so the remote never dead-ends
sub showMessage(t)
    setLoading(m.skel, false)
    m.rows.content = invalid
    m.status.text = t
    toTabs()
end sub

sub openTab(i)
    m.tab = i
    paintTabs()
    m.searchG.visible = (i = 3)
    m.rows.visible = (i <> 3)
    m.status.visible = (i <> 3)
    setLoading(m.skel, false)
    if i = 3 and m.q = "" then loadHistory()
    if i < 3 then
        m.autoSearchTimer.control = "stop"
        m.searchFocus = false
        if i = 2 and m.historyDirty then
            refreshTab(i)
            return
        end if
        s = m.sec[i]
        if s.root.getChildCount() = 0 then loadMore(i)   ' retry after an error
        showSection(i)
    else if i = 3 and m.q.trim() <> "" and m.shown <> m.q.trim() and not m.searching then
        m.autoSearchTimer.control = "stop"
        m.autoSearchTimer.control = "start"
    end if
end sub

function call(method, params, tag)
    t = CreateObject("roSGNode", "ApiTask")
    params.v = "5.199"
    params.access_token = m.token
    t.url = m.relay + "https://api.vk.com/method/" + method
    t.params = params
    t.tag = tag
    t.observeField("result", "onResult")
    t.control = "run"
    return t
end function

function webCall(url, params, tag)
    t = CreateObject("roSGNode", "ApiTask")
    t.url = m.relay + url
    t.params = params
    t.post = true
    t.headers = {Origin: "https://vkvideo.ru", Referer: "https://vkvideo.ru/"}
    t.tag = tag
    t.observeField("result", "onResult")
    t.control = "run"
    return t
end function

function fetchWebToken()
    return webCall("https://login.vk.ru/?act=get_anonym_token", {client_id: "52461373", client_secret: "o557NLIkAErNhakXrQ7A", scopes: "video_anonymous", isApiOauthAnonymEnabled: "false", version: "1", app_id: "6287487"}, "searchToken")
end function

function searchWeb(q)
    return webCall("https://api.vkvideo.ru/method/catalog.getVideoSearchWeb2?v=5.289&client_id=52461373", {screen_ref: "search_video_service", input_method: "keyboard", q: q, access_token: m.webToken}, "search")
end function

' VK calls whose answer we don't need (view telemetry)
sub fire(method, params)
    t = CreateObject("roSGNode", "ApiTask")
    params.v = "5.199"
    params.access_token = m.token
    t.url = m.relay + "https://api.vk.com/method/" + method
    t.params = params
    t.control = "run"
    if m.bg = invalid or m.bg.count() > 8 then m.bg = []
    m.bg.push(t)   ' keep references while they run
end sub

' What the vkvideo.ru player sends: a history record and a view (incViewCounter, needs a hash from getHashes).
' Watched time (VK "viewed_duration") is counted only by the player stats service on OK.ru: log in there with a
' VK stats token, then report watched ranges ("wr" items) every 30 s and on pause/seek/exit. Verified 2026-11-01.
sub viewStart()
    m.resumeReady = false
    m.ranges = []
    m.segStart = -1
    m.okKey = invalid
    m.stat = {vi: m.cur.ov_id, tc: m.cur.track_code, si: CreateObject("roDeviceInfo").GetRandomUUID().replace("-", "").left(13)}
    vid = m.cur.owner_id.toStr() + "_" + m.cur.id.toStr()
    if m.watched <> invalid then m.watched[vid] = true   ' gone from For you on the next refresh
    fire("video.addViewingHistoryRecord", {video_id: vid})
    m.hashTask = call("video.getHashes", {video: vid}, "hash")
    m.stokTask = call("video.getStatsToken", {env: "production"}, "stok")
end sub

function okCall(params, tag)
    params.format = "JSON"
    params.application_key = "CIOPGQJGDIHBABABA"
    t = CreateObject("roSGNode", "ApiTask")
    t.url = m.relay + "https://api.okcdn.ru/fb.do"
    t.params = params
    t.tag = tag
    t.observeField("result", "onResult")
    t.control = "run"
    return t
end function

sub onStats(r)
    d = r.data
    if r.tag = "hash" and d.response <> invalid and d.response.video <> invalid then
        fire("video.incViewCounter", {owner_id: m.cur.owner_id, video_id: m.cur.id, hash: d.response.video})
    else if r.tag = "stok" and d.response <> invalid and d.response.token <> invalid then
        sd = {version: 3, device_id: "roku" + m.stat.si, client_version: "1.0.125", client_type: "SDK_JS", auth_token: d.response.token}
        m.okTask = okCall({method: "auth.anonymLogin", session_data: FormatJson(sd)}, "oklogin")
    else if r.tag = "oklogin" and d.session_key <> invalid then
        m.okKey = d.session_key
        flushRanges()
    end if
end sub

sub flushRanges()
    if m.okKey = invalid or m.ranges.count() = 0 or m.stat.vi = invalid then return
    ms& = CreateObject("roDateTime").AsSeconds()
    ms& = ms& * 1000
    items = []
    for each rg in m.ranges
        c = {si: m.stat.si, vi: m.stat.vi, pl: "direct", qt: "fullhd", st: "auto", pm: rg, va: "52461373"}
        if m.stat.tc <> invalid then c.tc = m.stat.tc
        items.push({operation: "wr", type: 1, network: "excellent", timestamp: ms&, custom: c})
    end for
    data = {application: "@vkontakte/videoplayer-statistics:1.0.125", platform: "WEB", items: items}
    t = okCall({method: "log.externalLog", session_key: m.okKey, collector: "ok.mobile.apps.video", data: FormatJson(data)}, "oklog")
    m.bg.push(t)
    m.ranges = []
end sub

sub segEnd()
    if m.segStart < 0 then return
    e = Int(m.video.position)
    storeResume(e)
    if e > m.segStart then m.ranges.push(m.segStart.toStr() + "-" + e.toStr())
    m.segStart = -1
    flushRanges()   ' queued until the OK.ru login lands
end sub

sub viewEnd()
    segEnd()
end sub

' One compact, oldest-first list leaves room in the registry for both tokens.
sub storeResume(p)
    key = m.cur.owner_id.toStr() + "_" + m.cur.id.toStr()
    d = m.cur.duration
    if d = invalid or d = 0 then d = m.video.duration
    if p < 30 or (d > 0 and d - p <= 60) then p = 0
    saved = []
    for each entry in m.resumes
        if entry[0] <> key then saved.push(entry)
    end for
    saved.push([key, Int(p)])
    while saved.count() > 100
        saved.shift()
    end while
    m.resumes = saved
    m.reg.Write("resume", FormatJson(saved))
    m.reg.Flush()
end sub

' Where the user stopped: our saved position, else VK's viewed_duration (another device, or a reinstall wiped the registry)
function seenAt(v) as integer
    key = v.owner_id.toStr() + "_" + v.id.toStr()
    for each entry in m.resumes
        if entry[0] = key then return entry[1]
    end for
    if v.viewed_duration <> invalid then return v.viewed_duration
    return 0
end function

function resumeAt() as integer
    p = seenAt(m.cur)
    d = m.cur.duration
    if d = invalid then d = 0
    if p < 30 or (d > 0 and d - p <= 60) then return 0
    return p - 5
end function

' For you and Trends load in parallel from startup. Each section shows its first page (~4-7 videos) at once,
' then keeps paging in the background up to 36 videos, and loads further pages when the user nears the end.
sub resetSections()
    m.sec = [invalid, invalid, invalid]
    loadWatched()
    for i = 0 to 2
        newSection(i)
    end for
end sub

sub newSection(i)
    if i = 2 then m.historyDirty = false
    m.sec[i] = {root: CreateObject("roSGNode", "ContentNode"), seen: {}, n: 0, nf: "", done: false, task: invalid, err: ""}
    if i < 2 or m.tab = i then loadMore(i)
end sub

sub refreshTab(i)
    if i = 0 then loadWatched()
    newSection(i)
    m.rows.content = invalid
    showSection(i)
end sub

' VK's For you keeps recommending videos already watched; hide everything in the watch history ("My" section)
sub loadWatched()
    m.watched = invalid
    m.pend0 = invalid
    if m.token <> "" then m.watchedTask = call("catalog.getSection", {section_id: "PUldVA8AR0RzSVNUWE1JSmRSS0wESQ"}, "watched")
end sub

sub onWatched(d)
    m.watched = {}
    if d.response <> invalid and d.response.videos <> invalid then
        for each v in d.response.videos
            m.watched[v.owner_id.toStr() + "_" + v.id.toStr()] = true
        end for
    end if
    ' Other grids may already be visible when the watched set arrives.
    for each root in [m.sec[0].root, m.sec[1].root, m.sec[2].root, m.srows.content]
        if root <> invalid then
            for each row in root.getChildren(-1, 0)
                for each n in row.getChildren(-1, 0)
                    card(n.v, n)
                end for
            end for
        end if
    end for
    if m.pend0 <> invalid then
        p = m.pend0
        m.pend0 = invalid
        onSection(0, p)
    end if
end sub

sub loadMore(i)
    s = m.sec[i]
    if s.task <> invalid or s.done or m.token = "" then return
    p = {section_id: m.sections[i]}
    if s.nf <> "" then p.start_from = s.nf
    s.err = ""
    s.task = call("catalog.getSection", p, "sec" + i.toStr())
end sub

sub onRowFocus()
    if m.tab < 3 and m.rows.content <> invalid and m.rows.rowItemFocused[0] >= m.rows.content.getChildCount() - 2 then loadMore(m.tab)
end sub

sub onSection(i, d)
    if i = 0 and m.watched = invalid then   ' hold For you until the watch history is known
        m.pend0 = d
        return
    end if
    s = m.sec[i]
    s.task = invalid
    if d.error <> invalid then
        s.err = "Ошибка ВК: " + d.error.error_msg + chr(10) + "Нажмите OK, чтобы повторить"   ' a later page failed: keep what we have, retry on scroll
    else
        resp = d.response
        if resp = invalid then resp = {}
        vids = playable(resp.videos)
        for each v in vids
            k = v.owner_id.toStr() + "_" + v.id.toStr()
            if not s.seen.doesExist(k) and not (i = 0 and m.watched.doesExist(k)) then
                s.seen[k] = true
                addCard(s, v)
            end if
        end for
        s.nf = ""
        if resp.section <> invalid and resp.section.next_from <> invalid then s.nf = resp.section.next_from
        s.done = (s.nf = "")
        if i < 2 and s.n < 36 then loadMore(i)
    end if
    if m.tab = i then showSection(i)
end sub

' grid of 3-card rows, appended in place so focus and scroll survive new pages
sub addCard(s, v)
    if s.n mod 3 = 0 then s.root.createChild("ContentNode")
    s.root.getChild(s.root.getChildCount() - 1).appendChild(card(v))
    s.n = s.n + 1
end sub

sub showSection(i)
    s = m.sec[i]
    if m.token = "" then
        showMessage("Нет входа в ВК")
    else if s.n > 0 then
        m.status.text = ""
        setLoading(m.skel, false)
        if m.rows.content = invalid or not m.rows.content.isSameNode(s.root) then
            m.rows.content = s.root
            m.rows.jumpToRowItem = [0, 0]
        end if
        if m.autoGrid then
            m.autoGrid = false
            m.inTabs = false
            paintTabs()
        end if
        if not m.inTabs and not m.video.visible then m.rows.setFocus(true)
    else if s.task <> invalid then
        m.rows.content = invalid
        m.status.text = ""
        setLoading(m.skel, true)
    else if s.err <> "" then
        showMessage(s.err)
    else
        showMessage("Здесь пока пусто")
    end if
end sub

sub onResult(e)
    r = e.getData()
    if m.logging then return
    if r.data.error <> invalid then
        if type(r.data.error) = "roAssociativeArray" then
            if r.data.error.error_code = 5 then
                used = e.getRoSGNode().params.access_token
                if r.tag <> "search" and r.tag <> "searchToken" and used = m.token then
                    showLogin()
                    return
                end if
            end if
        end if
    end if
    if r.tag = "hash" or r.tag = "stok" or r.tag = "oklogin" or r.tag = "oklog" then
        onStats(r)
        return
    else if r.tag = "watched" then
        if e.getRoSGNode().isSameNode(m.watchedTask) then onWatched(r.data)
        return
    else if r.tag = "sugg" then
        if m.sugTask <> invalid and e.getRoSGNode().isSameNode(m.sugTask) and m.q.trim() <> "" then showList(r.data, false)
        return
    else if r.tag = "hist" then
        if m.hist <> invalid and e.getRoSGNode().isSameNode(m.hist) and m.q.trim() = "" then showList(r.data, true)
        return
    else if r.tag = "histadd" then
        loadHistory()   ' VK has moved the query to the top of its list
        return
    else if r.tag <> "search" and r.tag <> "searchToken" then
        i = r.tag.right(1).toInt()
        ' drop pages of a section that was reset (new tokens) meanwhile
        if m.sec[i].task <> invalid and e.getRoSGNode().isSameNode(m.sec[i].task) then onSection(i, r.data)
        return
    end if
    ' only the latest search counts
    if m.task = invalid then return
    if not e.getRoSGNode().isSameNode(m.task) then return
    m.searching = false
    setLoading(m.sskel, false)
    d = r.data
    if d.error <> invalid then
        if d.error.error_code = 9 or d.error.error_code = 6 then
            m.searchCalm = CreateObject("roDateTime").AsSeconds() + 60
            m.pendingSearch = ""
            m.shint.text = "ВК ограничил поиск, попробуйте через пару минут"
            return
        end if
    end if
    if m.pendingSearch <> "" then
        m.pendingSearch = ""
        runSearch()
        return
    end if
    q = m.searchQuery
    if q <> m.q.trim() then return
    if d.error <> invalid then
        if r.tag = "search" and d.error.error_code = 5 then
            m.webToken = ""
            m.webExpires = 0
            m.reg.Delete("web_token")
            m.reg.Delete("web_expired_at")
            m.reg.Flush()
            if not m.webRetried then
                m.webRetried = true
                m.searching = true
                setLoading(m.sskel, true)
                m.task = fetchWebToken()
                return
            end if
        end if
        m.shint.text = d.error.error_msg
        return
    end if
    if r.tag = "searchToken" then
        tokenData = d.data
        if tokenData = invalid then tokenData = {}
        if tokenData.access_token = invalid or tokenData.expired_at = invalid then
            m.shint.text = "Не удалось получить токен поиска, попробуйте ещё раз"
            return
        end if
        m.webToken = tokenData.access_token
        m.webExpires = tokenData.expired_at.toStr().toInt()
        if m.webToken = "" or m.webExpires <= CreateObject("roDateTime").AsSeconds() then
            m.shint.text = "Не удалось получить токен поиска, попробуйте ещё раз"
            return
        end if
        m.reg.Write("web_token", m.webToken)
        m.reg.Write("web_expired_at", m.webExpires.toStr())
        m.reg.Flush()
        m.searching = true
        setLoading(m.sskel, true)
        m.task = searchWeb(q)
        return
    end if
    vids = []
    if d.response <> invalid then
        if d.response.catalog_videos <> invalid then
            for each entry in d.response.catalog_videos
                if entry.video <> invalid then vids.push(entry.video)
            end for
        end if
    end if
    vids = playable(vids)
    m.srows.content = cards(vids, 2)
    m.shown = q
    m.shint.text = ""
    if vids.count() = 0 then m.shint.text = "Ничего не найдено"
    if vids.count() > 0 and m.searchFocus and m.tab = 3 and not m.video.visible and not m.inTabs then
        m.srows.setFocus(true)
        recordQuery()
    end if
    m.searchFocus = false
end sub

' rows of perRow cards; each card node carries its VK video object in field "v"
function cards(vids, perRow)
    root = CreateObject("roSGNode", "ContentNode")
    for i = 0 to vids.count() - 1
        if i mod perRow = 0 then row = root.createChild("ContentNode")
        row.appendChild(card(vids[i]))
    end for
    return root
end function

function card(v, n = invalid)
    if n = invalid then
        n = CreateObject("roSGNode", "ContentNode")
        n.addFields({v: v, progress: 0.0, watched: false})
    end if
    n.HDPosterUrl = thumb(v)
    n.title = clean(v.title)
    n.description = meta(v)
    n.ShortDescriptionLine2 = dur(v.duration)
    key = v.owner_id.toStr() + "_" + v.id.toStr()
    p = seenAt(v)
    progress = 0.0
    if v.duration <> invalid and v.duration > 0 then progress = p / v.duration
    if progress < 0 then progress = 0.0
    if progress > 1 then progress = 1.0
    n.progress = progress
    watched = m.watched <> invalid and m.watched.doesExist(key)
    ' History pages themselves prove a watch, even beyond loadWatched's first page.
    if m.sec[2].seen.doesExist(key) then watched = true
    n.watched = watched and p <= 0
    return n
end function

function playable(vids)
    out = []
    if vids = invalid then return out
    for each v in vids
        if v <> invalid and v.files <> invalid and (v.files.mp4_1080 <> invalid or v.files.mp4_720 <> invalid or v.files.hls <> invalid) then out.push(v)
    end for
    return out
end function

' ---------- formatting ----------
function dur(sec) as string
    if sec = invalid or sec = 0 then return ""
    h = Int(sec / 3600)
    mi = Int((sec mod 3600) / 60)
    se = sec mod 60
    ss = se.toStr()
    if se < 10 then ss = "0" + ss
    if h > 0 then
        ms = mi.toStr()
        if mi < 10 then ms = "0" + ms
        return h.toStr() + ":" + ms + ":" + ss
    end if
    return mi.toStr() + ":" + ss
end function

function meta(v) as string
    parts = []
    n = v.views
    if n <> invalid then
        if n >= 1000000 then
            parts.push((Int(n / 100000) / 10).toStr().replace(".", ",") + " млн просмотров")
        else if n >= 1000 then
            parts.push(Int(n / 1000).toStr() + " тыс. просмотров")
        else
            parts.push(n.toStr() + " " + plural(n, "просмотр", "просмотра", "просмотров"))
        end if
    end if
    if v.date <> invalid and v.date > 0 then parts.push(ago(v.date))
    return parts.join("  ·  ")
end function

' "3 часа назад", "2 дня назад" ... from a unix upload time
function ago(ts) as string
    d = CreateObject("roDateTime").AsSeconds() - ts
    if d < 3600 then
        n = Int(d / 60)
        if n < 1 then return "только что"
        return n.toStr() + " " + plural(n, "минуту", "минуты", "минут") + " назад"
    end if
    for each u in [[31536000, "год", "года", "лет"], [2592000, "месяц", "месяца", "месяцев"], [604800, "неделю", "недели", "недель"], [86400, "день", "дня", "дней"], [3600, "час", "часа", "часов"]]
        n = Int(d / u[0])
        if n >= 1 then return n.toStr() + " " + plural(n, u[1], u[2], u[3]) + " назад"
    end for
    return ""
end function

function plural(n, one, few, many) as string
    t = n mod 100
    if t >= 11 and t <= 14 then return many
    t = n mod 10
    if t = 1 then return one
    if t >= 2 and t <= 4 then return few
    return many
end function

' smallest unpadded image that covers the 608 px card (VK also sends letterboxed "with_padding" variants)
function thumb(v) as string
    if v.image = invalid then return ""
    best = invalid
    for each im in v.image
        if im.with_padding = invalid and (best = invalid or (best.width < 608 and im.width > best.width) or (im.width >= 608 and im.width < best.width)) then best = im
    end for
    if best = invalid and v.image.count() > 0 then best = v.image[v.image.count() - 1]
    if best = invalid then return ""
    return best.url
end function

' Drop characters the Roku system font has no glyph for (emoji, pictographs, flags, variation selectors,
' zero-width joiners) so titles never show empty boxes; keep Latin, Cyrillic, Greek, general punctuation,
' currency and letterlike symbols (№, ™).
function clean(t) as string
    if t = invalid then return ""
    out = ""
    for i = 1 to Len(t)
        ch = Mid(t, i, 1)
        c = Asc(ch)
        ' whitelist of what the Roku system font draws (anything else renders as a box): Latin + Latin-1/Ext-A, Greek, Cyrillic,
        ' dashes/quotes/bullet/ellipsis, currency, № and ™. A dropped emoji often separates two words, so it becomes a space.
        keep = (c >= 32 and c <= 126) or (c >= 160 and c <= 383) or (c >= 880 and c <= 1279) or (c >= &h2010 and c <= &h2027) or (c >= &h2030 and c <= &h203A) or (c >= &h20A0 and c <= &h20BF) or c = &h2116 or c = &h2122
        if keep then out = out + ch else out = out + " "
    end for
    return m.spaces.ReplaceAll(out, " ").Trim()
end function

' ---------- search ----------
' Roku keyboards have no Cyrillic; suggestions arrive first, full search follows a 2.5 s typing pause.
sub fillKb()
    ' one layout key cycles RU -> EN -> digits -> RU
    if m.lang = "en" then
        keys = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("")
        keys.append(["Пробел", "Стереть", "123"])
    else if m.lang = "num" then
        keys = "1234567890".split("")
        keys.append(["Пробел", "Стереть", "АБВ"])
    else
        keys = "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ".split("")
        keys.append(["Пробел", "Стереть", "ABC"])
    end if
    keys.push("Найти")
    c = CreateObject("roSGNode", "ContentNode")
    for each k in keys
        c.createChild("ContentNode").title = k
    end for
    m.kb.content = c
    ' history list starts under the last key row and fills the space down to y=1020
    rows = Int((keys.count() + 5) / 6)
    y = 224 + rows * 70 + 24
    m.top.findNode("recentHdr").translation = [32, y]
    m.recent.translation = [32, y + 40]
    m.recent.numRows = Int((1020 - y - 40 + 4) / 52)
end sub

sub onKey()
    k = m.kb.content.getChild(m.kb.itemSelected).title
    if k = "Найти" then
        focusResults()
        return
    end if
    langs = {"ABC": "en", "АБВ": "ru", "123": "num"}
    if langs.doesExist(k) then
        m.lang = langs[k]
        fillKb()
        m.kb.jumpToItem = m.kb.content.getChildCount() - 2
        return
    else if k = "Стереть" then
        if m.q.len() > 0 then m.q = m.q.left(m.q.len() - 1)
    else if k = "Пробел" then
        m.q = m.q + " "
    else
        if k = "Ё" then k = "ё" else k = LCase(k)   ' LCase maps Ё (U+0401) to С (U+0421)
        m.q = m.q + k
    end if
    typed()
end sub

sub typed()
    setQuery(m.q)
    m.searchFocus = false
    m.pendingSearch = ""
    m.shown = invalid
    m.sugTask = invalid
    m.srows.content = invalid
    setLoading(m.sskel, false)
    m.shint.text = "Поиск через 2,5 с · «Найти» или → — сразу"
    m.searchTimer.control = "stop"
    m.autoSearchTimer.control = "stop"
    if m.q.trim() = "" then
        runSearch()
        loadSuggestions()
    else
        m.searchTimer.control = "start"
        m.autoSearchTimer.control = "start"
    end if
end sub

' Under the keyboard: VK search history while the query is empty, VK autocomplete once something is typed.
' show_suggests + input_method=keyboard is what vkvideo.ru sends per keystroke; it does not touch history.
sub loadSuggestions()
    q = m.q.trim()
    if q = "" then
        m.sugTask = invalid
        loadHistory()
    else if m.token <> "" then
        m.sugTask = call("catalog.getVideoSearch", {q: q, show_suggests: 1, screen_ref: "search_video_service", input_method: "keyboard"}, "sugg")
    end if
end sub

sub setQuery(q)
    m.q = q
    m.queryLbl.text = q
    m.top.findNode("qph").visible = (q = "")
end sub

' VK search history ("Недавние"), read with the official token; VK has no method to delete it
sub loadHistory()
    if m.token <> "" then m.hist = call("catalog.getVideoSearch", {}, "hist")
end sub

sub showList(d, history)
    c = CreateObject("roSGNode", "ContentNode")
    if d.response <> invalid and d.response.suggestions <> invalid then
        for each sg in d.response.suggestions
            ty = sg.type
            if ty = invalid then ty = ""
            keep = sg.title <> invalid and (ty = "recent") = history
            if c.getChildCount() < 8 and keep then c.createChild("ContentNode").title = clean(sg.title)
        end for
    end if
    if history then m.top.findNode("recentHdr").text = "Недавние" else m.top.findNode("recentHdr").text = "Подсказки"
    has = c.getChildCount() > 0
    if m.recent.hasFocus() and not has then
        m.searchFocus = false
        m.kb.setFocus(true)
    end if
    m.recent.content = c
    m.recent.visible = has
    m.top.findNode("recentHdr").visible = has
end sub

sub onRecent()
    setQuery(m.recent.content.getChild(m.recent.itemSelected).title)
    typed()
    focusResults()
end sub

sub autoSearch()
    if CreateObject("roDateTime").AsSeconds() < m.searchCalm then return
    runSearch()
end sub

sub runSearch()
    m.autoSearchTimer.control = "stop"
    if m.logging or m.tab <> 3 or m.video.visible then return
    m.searchTimer.control = "stop"
    q = m.q.trim()
    if q = "" then   ' erased: back to the empty state
        m.shown = invalid
        m.srows.content = invalid
        setLoading(m.sskel, false)
        m.shint.text = "Наберите запрос — поиск через 2,5 с · → к результатам"
        return
    end if
    if m.searching then
        if m.searchQuery <> q then m.pendingSearch = q else m.pendingSearch = ""
        m.shint.text = ""
        setLoading(m.sskel, true)
        return
    end if
    if m.shown = q then return
    m.searching = true
    m.searchQuery = q
    m.webRetried = false
    m.srows.content = invalid
    m.shint.text = ""
    setLoading(m.sskel, true)
    if m.webToken = "" or m.webExpires <= CreateObject("roDateTime").AsSeconds() then
        m.task = fetchWebToken()
    else
        m.task = searchWeb(q)
    end if
end sub

' The query goes to VK search history only once the user commits to the results
' (moves into the results or plays one). The official-token call records it; its results have no files.
sub recordQuery()
    if m.shown = invalid or m.shown = m.recorded then return
    m.recorded = m.shown
    m.histAdd = call("catalog.getVideoSearch", {q: m.shown, need_blocks: 1}, "histadd")
end sub

sub focusKb()
    m.inTabs = false
    paintTabs()
    m.kb.setFocus(true)
end sub

' ---------- playback: 1080p, drop to 720p after 2 real rebuffers; never below 720p (user requirement) ----------
sub onPick(e)
    m.autoSearchTimer.control = "stop"
    m.searchFocus = false
    m.list = e.getRoSGNode()
    if m.list.isSameNode(m.srows) then recordQuery()
    sel = m.list.rowItemSelected
    m.picked = m.list.content.getChild(sel[0]).getChild(sel[1])
    m.cur = m.picked.v
    viewStart()
    play(firstQuality(), resumeAt())
end sub

'  HLS starts in ~1 segment over one kept-alive connection; progressive mp4 makes Roku open ~6 sequential
'  TLS connections across the ocean (11-14 s). The relay strips HLS variants below 720p and above 1080p.
function firstQuality() as string
    if m.relay <> "" and m.cur.files.hls <> invalid then return "hls"   ' relay answers with the 1080p media playlist (Roku stalls on VK masters)
    if m.cur.files.mp4_1080 <> invalid then return "mp4_1080"
    if m.cur.files.mp4_720 <> invalid then return "mp4_720"
    return "hls"
end function

sub play(k, startAt)
    m.quality = k
    m.failed = false
    m.rebuf = 0
    m.prev = ""
    c = CreateObject("roSGNode", "ContentNode")
    c.url = m.relay + m.cur.files[k]
    if k = "hls" and m.relay <> "" then c.url = m.relay + "h/" + m.cur.files.hls.mid(8)   ' /KEY/h/host/path: relative segment URIs resolve under it
    c.streamFormat = "mp4"
    if k = "hls" then c.streamFormat = "hls"
    c.title = m.cur.title
    c.playStart = startAt
    segEnd()
    m.video.control = "stop"
    m.video.content = c
    m.video.visible = true
    m.osd.setFocus(true)   ' keys go to our controls, not the Video node (it eats presses even with enableUI=false)
    m.video.control = "play"
    m.target = -1
    m.top.findNode("osdTitle").text = clean(m.cur.title)
    showOsd()
end sub

' Own player controls (native trickplay UI is off): OK = pause/resume at once,
' left/right = seek 10 s at once, hold = accelerating scrub; loading starts 0.6 s after the last press, no OK needed.
sub showOsd()
    m.osd.visible = true
    drawOsd()
    m.osdTimer.control = "stop"
    m.osdTimer.control = "start"
end sub

sub hideOsd()
    st = m.video.state
    if m.failed or st = "paused" or st = "buffering" or m.target >= 0 then return
    m.osd.visible = false
end sub

sub drawOsd()
    p = m.target
    if p < 0 then p = m.video.position
    d = m.cur.duration   ' VK knows it up front; Video.duration still holds the previous video while loading
    if d = invalid or d = 0 then d = m.video.duration
    w = 0
    if d > 0 then w = Int(1728 * p / d)
    m.top.findNode("osdFill").width = w
    m.top.findNode("osdPos").text = clock(p)
    m.top.findNode("osdDur").text = ""
    if d > 0 then m.top.findNode("osdDur").text = clock(d)
    icon = ""
    if m.video.state = "paused" then icon = "Пауза"
    if m.video.state = "buffering" then icon = "Загрузка…"
    if m.target >= 0 then icon = "Перемотка"
    if m.failed then icon = "Ошибка"
    m.top.findNode("osdIcon").text = icon
end sub

function clock(sec) as string
    t = dur(Int(sec))
    if t = "" then t = "0:00"
    return t
end function

sub onPos()
    if m.osd.visible and m.target < 0 then drawOsd()
    if m.segStart >= 0 and m.video.position - m.segStart >= 30 then   ' report watched time every 30 s, like the web player
        segEnd()
        m.segStart = Int(m.video.position)
    end if
end sub

sub nudge(d)
    if m.target < 0 then m.target = m.video.position
    m.target = m.target + d
    if m.target < 0 then m.target = 0
    if m.video.duration > 0 and m.target > m.video.duration - 5 then m.target = m.video.duration - 5
    m.seekTimer.control = "stop"
    showOsd()
end sub

sub onHold()
    m.holdN = m.holdN + 1
    stepSec = 10 * (1 + Int(m.holdN / 2))
    if stepSec > 120 then stepSec = 120
    nudge(m.holdDir * stepSec)
end sub

sub commitSeek()
    if m.target < 0 then return
    segEnd()   ' close the watched range before position jumps
    m.prev = ""   ' a seek's buffering is not a stall
    m.video.seek = m.target
    m.target = -1
    showOsd()
end sub

function playerKey(key, press) as boolean
    dir = 0
    if key = "right" or key = "fastforward" then dir = 1
    if key = "left" or key = "rewind" then dir = -1
    if not press then
        if dir <> 0 then
            m.holdTimer.control = "stop"
            m.holdDir = 0
            m.seekTimer.control = "start"
        end if
        return dir <> 0
    end if
    if key = "back" then
        closeVideo()
    else if key = "OK" or key = "play" then
        if m.video.state = "paused" then m.video.control = "resume" else m.video.control = "pause"
        showOsd()
    else if dir <> 0 then
        if m.holdDir = dir then return true   ' key auto-repeat while held
        m.holdDir = dir
        m.holdN = 0
        nudge(dir * 10)
        m.holdTimer.control = "start"
    else
        showOsd()
    end if
    return true
end function

sub onVideoState()
    st = m.video.state
    if st = "playing" then
        m.resumeReady = true
        if m.segStart < 0 then m.segStart = Int(m.video.position)
    else
        segEnd()
    end if
    ' count only stalls during playback; trickplay goes paused -> buffering and must not downgrade quality
    if st = "buffering" and m.prev = "playing" then
        m.rebuf = m.rebuf + 1
        if m.rebuf >= 2 and m.quality = "mp4_1080" and m.cur.files.mp4_720 <> invalid then
            play("mp4_720", m.video.position)
            return
        end if
    else if st = "error" then
        if m.quality = "hls" and (m.cur.files.mp4_1080 <> invalid or m.cur.files.mp4_720 <> invalid) then
            m.cur.files.delete("hls")
            play(firstQuality(), m.video.position)   ' HLS failed: progressive mp4, still >= 720p
            return
        end if
        if m.quality = "mp4_1080" and m.cur.files.mp4_720 <> invalid then
            play("mp4_720", m.video.position)   ' still >= 720p
            return
        end if
        m.failed = true   ' keep the player open with the reason; Back returns to the list
        m.top.findNode("osdTitle").text = "Не удалось воспроизвести видео"
        showOsd()
    else if st = "finished" and m.prev <> "" then   ' a "finished" right after a fallback restart is the old stream ending
        storeResume(0)
        m.resumeReady = false
        closeVideo()
    end if
    m.prev = st
    if st = "buffering" or (st = "playing" and m.osd.visible) then showOsd() else if m.osd.visible then drawOsd()   ' re-arm auto-hide once loading ends
end sub

sub closeVideo()
    if m.segStart < 0 and m.resumeReady then storeResume(Int(m.video.position))
    viewEnd()
    if m.video.position > 0 then   ' the card holds VK's viewed_duration from load time: replace it with where we stopped
        v = m.picked.v
        v.viewed_duration = Int(m.video.position)
        m.picked.v = v
        card(v, m.picked)
    end if
    m.historyDirty = true
    m.resumeReady = false
    m.video.control = "stop"
    m.video.visible = false
    m.osd.visible = false
    m.holdTimer.control = "stop"
    m.seekTimer.control = "stop"
    m.target = -1
    if m.list.content <> invalid then m.list.setFocus(true) else toTabs()
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if m.logging then return loginKey(key, press)
    if m.video.visible then return playerKey(key, press)
    if not press then return false
    if m.tab = 3 and (key.left(4) = "Lit_" or key = "backspace") then   ' typing from the Roku mobile app keyboard (incl. phone dictation)
        if key = "backspace" then m.q = m.q.left(m.q.len() - 1) else m.q = m.q + LCase(key.mid(4))
        typed()
        return true
    end if
    if m.inTabs then
        m.autoGrid = false
        if key = "back" then return false   ' let Back exit the app from the tab bar
        if key = "left" and m.tab > 0 then
            openTab(m.tab - 1)
        else if key = "right" and m.tab < 3 then
            openTab(m.tab + 1)
        else if (key = "OK" or key = "down") and m.tab = 3 then
            focusKb()
        else if key = "OK" then
            refreshTab(m.tab)   ' OK on a tab reloads it from VK
        else if key = "down" and m.rows.content = invalid then
            openTab(m.tab)   ' error / empty: retry
        else if key = "down" and m.rows.content <> invalid then
            m.inTabs = false
            paintTabs()
            m.rows.setFocus(true)
        end if
        return true
    end if
    if m.kb.hasFocus() then
        if key = "up" or key = "back" then
            toTabs()
        else if key = "down" and m.recent.visible then
            m.recent.setFocus(true)
        else if key = "right" then
            focusResults()
        end if
        return true
    end if
    if m.recent.hasFocus() then
        if key = "up" or key = "back" then
            m.searchFocus = false
            m.kb.setFocus(true)
        else if key = "right" then
            focusResults()
        end if
        return true
    end if
    if m.srows.hasFocus() then
        if key = "left" or key = "back" then
            m.searchFocus = false
            m.kb.setFocus(true)
        else if key = "up" then
            toTabs()
        end if
        return true
    end if
    if m.rows.hasFocus() and (key = "back" or key = "up")   ' up reaches us only when the RowList is already on its top row then
        toTabs()
        return true
    end if
    return false
end function

sub focusResults()
    m.searchFocus = true
    runSearch()
    if m.srows.content <> invalid and m.srows.content.getChildCount() > 0 then
        m.srows.setFocus(true)
        recordQuery()
        m.searchFocus = false
    end if
end sub
