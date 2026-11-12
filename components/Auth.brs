' TV QR login uses the same public VK Android client as login.py. Auth requests go directly to VK.
sub initLogin()
    m.login = m.top.findNode("login")
    m.loginQr = m.top.findNode("loginQr")
    m.loginCode = m.top.findNode("loginCode")
    m.loginKb = m.top.findNode("loginKb")
    m.loginHint = m.top.findNode("loginHint")
    m.loginTimer = m.top.findNode("loginTimer")
    m.loginTimer.observeField("fire", "loginTick")
    m.loginKb.observeField("itemSelected", "onLoginDigit")
    keys = CreateObject("roSGNode", "ContentNode")
    for each k in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "Стереть", "Войти"]
        keys.createChild("ContentNode").title = k
    end for
    m.loginKb.content = keys
    m.logging = false
end sub

sub loadApp()
    m.logging = false
    m.loginTimer.control = "stop"
    m.authTask = invalid
    m.anon = ""
    m.authHash = ""
    m.login.visible = false
    m.loginQr.removeChildrenIndex(m.loginQr.getChildCount(), 0)
    m.authDigits = ""
    m.authSubmit = false
    m.top.findNode("loginDigits").text = ""
    m.searching = false
    m.pendingSearch = ""
    m.shown = invalid
    m.recorded = invalid
    m.task = invalid
    m.sugTask = invalid
    m.srows.content = invalid
    m.recent.visible = false
    m.top.findNode("recentHdr").visible = false
    setQuery("")
    m.autoGrid = true
    toTabs()
    resetSections()
    loadHistory()
    openTab(0)
end sub

sub showLogin()
    if m.logging then return
    m.logging = true
    m.token = ""
    m.stoken = ""
    m.reg.Delete("token")
    m.reg.Delete("stoken")
    m.reg.Flush()
    m.searchTimer.control = "stop"
    setLoading(m.skel, false)
    setLoading(m.sskel, false)
    if m.video.visible then closeVideo()
    m.login.visible = true
    m.login.setFocus(true)
    m.anon = ""
    m.authHash = ""
    m.authTask = invalid
    m.authExpires = 0
    m.authDigits = ""
    m.authSubmit = false
    m.loginCode.visible = false
    m.loginHint.text = "Получаем QR-код…"
    loginTick()
end sub

sub authRequest(method, params, stage)
    m.loginTimer.control = "stop"
    t = CreateObject("roSGNode", "ApiTask")
    params.v = "5.199"
    t.url = "https://api.vk.com/method/" + method
    if stage = "anon" then t.url = "https://oauth.vk.com/get_anonym_token"
    t.params = params
    t.post = true
    t.tag = stage
    t.observeField("result", "onAuthResult")
    m.authTask = t
    t.control = "run"
end sub

sub loginTick()
    if not m.logging or m.authTask <> invalid then return
    if m.anon = "" then
        authRequest("", {client_id: "2274003", client_secret: "hHbZxrka2uZ6jB1inYsH"}, "anon")
    else if m.authHash = "" or CreateObject("roDateTime").AsSeconds() >= m.authExpires then
        m.loginCode.visible = false
        m.loginQr.visible = true
        m.login.setFocus(true)
        m.loginQr.removeChildrenIndex(m.loginQr.getChildCount(), 0)
        m.authDigits = ""
        m.authSubmit = false
        m.top.findNode("loginDigits").text = ""
        m.loginHint.text = "Обновляем QR-код…"
        authRequest("auth.getAuthCode", {client_id: "2274003", device_name: "Roku TV", access_token: m.anon}, "code")
    else
        authRequest("auth.checkAuthCode", {client_id: "2274003", auth_hash: m.authHash, access_token: m.anon}, "check")
    end if
end sub

sub onAuthResult(e)
    if not m.logging or m.authTask = invalid then return
    if not e.getRoSGNode().isSameNode(m.authTask) then return
    stage = m.authTask.tag
    m.authTask = invalid
    d = e.getData().data
    r = d.response
    if d.error <> invalid then
        m.loginHint.text = "Не удалось связаться с ВК. Повторяем…"
        if stage = "validate" then m.loginHint.text = "Код не принят. Проверьте цифры и нажмите «Войти»."
        if type(d.error) = "roAssociativeArray" then
            if d.error.error_code = 5 then
                m.anon = ""
                m.authHash = ""
                m.authExpires = 0
            end if
        end if
    else if stage = "anon" and d.token <> invalid and d.token <> "" then
        m.anon = d.token
        loginTick()
        return
    else if stage = "code" and type(r) = "roAssociativeArray" then
        if r.auth_url <> invalid and r.auth_hash <> invalid and r.auth_url <> "" and r.auth_hash <> "" then
            m.authHash = r.auth_hash
            now = CreateObject("roDateTime").AsSeconds()
            m.authExpires = now + 180
            if r.expires_in <> invalid then
                m.authExpires = r.expires_in
                if m.authExpires < 1000000000 then m.authExpires = now + m.authExpires
            end if
            m.loginHint.text = "Ожидаем подтверждения на телефоне…"
            drawLoginQr(r.auth_url)
        else
            m.loginHint.text = "ВК не прислал ссылку для входа. Повторяем…"
        end if
    else if type(r) = "roAssociativeArray" then
        if r.access_token <> invalid and r.access_token <> "" then
            m.token = r.access_token
            m.reg.Write("token", m.token)
            m.reg.Flush()
            loadApp()
            return
        end if
        if r.status = 5 and not m.loginCode.visible then
            m.loginQr.visible = false
            m.loginCode.visible = true
            m.loginHint.text = "Введите цифры с помощью пульта и нажмите «Войти». Назад — новый QR-код."
            m.loginKb.jumpToItem = 0
            m.loginKb.setFocus(true)
        else if stage = "validate" then
            m.authDigits = ""
            m.top.findNode("loginDigits").text = ""
            m.loginHint.text = "Код отправлен. Ожидаем подтверждения…"
        end if
    else
        m.loginHint.text = "ВК не ответил. Повторяем…"
    end if
    if m.authSubmit and m.loginCode.visible then
        submitLoginCode()
    else
        m.loginTimer.control = "start"
    end if
end sub

' White quiet zone (4 modules); horizontal runs keep the SceneGraph node count small.
sub drawLoginQr(link)
    matrix = qrMatrix(link)
    if matrix = invalid then
        m.loginHint.text = "Откройте на телефоне: " + link
        return
    end if
    n = matrix.count()
    scale = Int(492 / (n + 8))
    bg = m.loginQr.createChild("Rectangle")
    bg.width = (n + 8) * scale
    bg.height = bg.width
    bg.color = "0xFFFFFFFF"
    for y = 0 to n - 1
        x = 0
        while x < n
            if matrix[y][x] then
                start = x
                while x < n
                    if not matrix[y][x] then exit while
                    x = x + 1
                end while
                b = m.loginQr.createChild("Rectangle")
                b.translation = [(start + 4) * scale, (y + 4) * scale]
                b.width = (x - start) * scale
                b.height = scale
                b.color = "0x000000FF"
            else
                x = x + 1
            end if
        end while
    end for
end sub

sub onLoginDigit()
    loginDigit(m.loginKb.content.getChild(m.loginKb.itemSelected).title)
end sub

sub loginDigit(k)
    if k = "Войти" then
        if m.authDigits = "" then return
        if m.authTask <> invalid then
            if m.authTask.tag = "validate" then return
        end if
        m.authSubmit = true
        m.loginHint.text = "Проверяем код…"
        if m.authTask = invalid then submitLoginCode()
    else if k = "Стереть" then
        if m.authDigits.len() > 0 then m.authDigits = m.authDigits.left(m.authDigits.len() - 1)
    else if k.len() = 1 and k >= "0" and k <= "9" and m.authDigits.len() < 12 then
        m.authDigits = m.authDigits + k
    end if
    m.top.findNode("loginDigits").text = m.authDigits
end sub

sub submitLoginCode()
    m.authSubmit = false
    if CreateObject("roDateTime").AsSeconds() >= m.authExpires then
        loginTick()
    else
        authRequest("auth.validateAuthCode", {access_token: m.anon, auth_hash: m.authHash, validation_code: m.authDigits}, "validate")
    end if
end sub

function loginKey(key, press) as boolean
    if not press then return false
    if m.loginCode.visible then
        if key = "back" then
            m.authTask = invalid
            m.authHash = ""
            loginTick()
            return true
        else if key.left(4) = "Lit_" then
            loginDigit(key.mid(4))
            return true
        else if key = "backspace" then
            loginDigit("Стереть")
            return true
        end if
    else if key = "OK" then
        loginTick()
        return true
    else if key = "back" then
        return false
    end if
    return false
end function
