#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook
InstallKeybdHook(true, true)

; ============================================================
; 手机按钮 -> 输入法语音输入（默认微信：Ctrl+Win+Shift 切换式）+ 自动回车
;
; 状态的唯一权威是电脑端，写进 state.txt，手机只读不猜：
;   0 = idle   待命
;   1 = rec    正在录音
;   2 = ready  录音已结束，文字在识别或已上屏，等手机上点「发送」（手动模式）
;   3 = proc   正在识别 / 正在发送，不接受新指令
;
; 交互：
;   第 1 次点：记录当前前台窗口，开始录音
;   第 2 次点：结束录音
;       自动模式：按 enter.txt 里配的次数与间隔连按回车
;       手动模式：等"识别上屏的时间"再转 ready，手机上再点一次「发送」才回车
;
; 为什么按多次：文字越长识别越慢，按一次太早会落空；次数和间隔可在 enter.txt 里调。
;
; 安全约束：
;   只有前台窗口还是「开始录音时那个窗口」，才会发回车；变了就跳过。
;   服务重启时 server.ps1 会把 state.txt 清零，本脚本启动时也不继承上次的录音状态，
;   所以不会出现"重启后接着旧状态、往随便哪个窗口误发回车"。
;
; 自愈（v1.3.1）：
;   相位只在内存里，state.txt 只是它的镜像。以前只在切换时写一次，
;   一旦外部改了文件、或某次定时器没跑起来，两边就永久分家 —— 手机显示待命、
;   脚本卡在"待发送/识别中"拒绝一切点击，看起来就是"点了没反应"。
;   现在 SyncState 每 500ms 把内存相位回写一次（不一致才写），proc 卡太久会强制回待命。
;
; 想换成豆包输入法（右 Alt）时：把 SendWeChat() 换成按下右 Alt。
; 注意：AHK v2 没有 FileWrite 函数，写文件要用 FileOpen(...).Write(...)。
; ============================================================

base      := A_ScriptDir
flagPath  := base "\trigger.flag"
sendPath  := base "\send.flag"
statePath := base "\state.txt"
modePath  := base "\mode.txt"
logPath   := base "\ahk.log"
pidPath   := base "\ahk.pid"
enterPath := base "\enter.txt"
resetPath := base "\reset.flag"

; 把自身 PID 写出去，停止脚本只认这个进程，不会误杀别的 AutoHotkey
try {
    f := FileOpen(pidPath, "w", "UTF-8")
    f.Write(DllCall("GetCurrentProcessId"))
    f.Close()
}

; 一启动就是干净的：不继承上一次的录音状态
phase      := "idle"
phaseSince := A_TickCount
startWin   := 0
lastHit    := 0
enterLeft  := 0
; 脚本自己按快捷键时留的静默窗口。目前没有监听者（见文件末尾的说明），
; 保留它是为了让"自己发的键"和"用户按的键"这两类信号天然分开，将来要加监听不用再动结构
suppressUntil := 0
WriteState("0")
Log("脚本已启动，PID=" DllCall("GetCurrentProcessId"))
SetTimer(WatchFlag, 80)
SetTimer(WatchSend, 120)
SetTimer(WatchReset, 150)
SetTimer(SyncState, 500)

Log(txt) {
    global logPath
    try FileAppend(FormatTime(, "HH:mm:ss") "  " txt "`n", logPath, "UTF-8")
}

ReadMode() {
    global modePath
    if FileExist(modePath) {
        try {
            m := Trim(FileRead(modePath, "UTF-8"))
            if (m = "manual")
                return "manual"
        }
    }
    return "auto"
}

WriteState(v) {
    global statePath
    try {
        f := FileOpen(statePath, "w", "UTF-8")
        f.Write(v)
        f.Close()
    }
}

PhaseCode(p) {
    if (p = "rec")
        return "1"
    if (p = "ready")
        return "2"
    if (p = "proc")
        return "3"
    return "0"
}

; 切相位时同时刷新时间戳并写盘，避免"改了内存忘了写文件"
SetPhase(p) {
    global phase, phaseSince
    phase      := p
    phaseSince := A_TickCount
    WriteState(PhaseCode(p))
}

; enter.txt 里写「次数,间隔毫秒」，比如 3,1200
; 不写就用默认 3 次 × 1.2 秒；识别慢的长文本可以改成 6,1500
ReadEnterCfg() {
    global enterPath
    cfg := {count: 3, delay: 1200, readyDelay: 3600}

    if !FileExist(enterPath)
        return cfg

    t := ""
    try t := Trim(FileRead(enterPath, "UTF-8"))
    if (t = "")
        return cfg

    parts := StrSplit(t, ",")
    if (parts.Length >= 1) {
        n := parts[1] + 0
        if (n >= 1 && n <= 20)
            cfg.count := n
    }
    if (parts.Length >= 2) {
        d := parts[2] + 0
        if (d >= 300 && d <= 10000)
            cfg.delay := d
    }

    cfg.readyDelay := cfg.count * cfg.delay
    if (cfg.readyDelay < 2000)
        cfg.readyDelay := 2000
    return cfg
}

; 把内存相位回写成文件（不一致才写），并在 proc 卡太久时自救
SyncState() {
    global phase, statePath, phaseSince

    want := PhaseCode(phase)
    cur  := ""
    if FileExist(statePath) {
        try cur := Trim(FileRead(statePath, "UTF-8"))
    }
    if (cur != want)
        WriteState(want)

    ; 定时器丢失或某条 path 卡住时，不能让脚本永远拒绝点击
    if (phase = "proc") {
        cfg := ReadEnterCfg()
        limit := cfg.readyDelay + 15000
        if (A_TickCount - phaseSince > limit) {
            Log("识别/发送超时 " Round((A_TickCount - phaseSince) / 1000) "s，强制回到待命")
            SetPhase("idle")
        }
    }
}

WatchFlag() {
    global flagPath, phase, lastHit, startWin, enterLeft

    if !FileExist(flagPath)
        return

    try FileDelete(flagPath)

    ; 只挡真正的连点（两次点击间隔小于 120ms）。以前是 600ms，
    ; 那会把用户正常快点点第二下也吞掉，手机和电脑就对不上了。
    now := A_TickCount
    if (now - lastHit < 120) {
        Log("连点太快，忽略这一次")
        return
    }
    lastHit := now

    if (phase = "rec") {
        SendWeChat()
        SetPhase("proc")
        cfg := ReadEnterCfg()
        if (ReadMode() = "auto") {
            enterLeft := cfg.count
            SetTimer(DoEnter, -cfg.delay)
            Log("结束录音，回车 " enterLeft " 次，间隔 " cfg.delay "ms")
        } else {
            SetTimer(MarkReady, -cfg.readyDelay)
            Log("结束录音（手动），" cfg.readyDelay "ms 后标记待发送")
        }
        return
    }

    if (phase = "idle") {
        SendWeChat()
        startWin := WinExist("A")
        SetPhase("rec")
        Log("开始录音，目标窗口 " startWin)
        return
    }

    if (phase = "ready") {
        ; 文字已经上屏、在等用户点发送。这时点"开始说话"意思是放弃这次发送，
        ; 回到待命，让用户能立刻重新录 —— 总比静默忽略、像坏了一样好。
        SetPhase("idle")
        Log("放弃这次待发送，回到待命")
        return
    }

    ; proc 期间不接受新指令，避免"以为停下来了其实又开一次"
    Log("正在识别/发送中，忽略这次点击")
}

; 手机上点「取消这次」：不管当前在哪个阶段，一律回待命，绝不碰输入法
WatchReset() {
    global resetPath, phase

    if !FileExist(resetPath)
        return
    try FileDelete(resetPath)

    if (phase = "idle")
        return
    SetPhase("idle")
    Log("收到取消指令，回到待命")
}

; 手动模式：页面点「发送」时写 send.flag
WatchSend() {
    global sendPath, phase

    if !FileExist(sendPath)
        return
    try FileDelete(sendPath)

    if (phase != "ready") {
        Log("当前不是待发送状态（" phase "），忽略发送指令")
        return
    }

    SetPhase("proc")
    Log("收到手动发送指令")
    SendEnterOnce()
    SetTimer(FinishSend, -1500)
}

MarkReady() {
    global phase
    if (phase != "proc")
        return

    SetPhase("ready")
    if (!WindowStillTarget())
        Log("注意：前台窗口已切换，之后点发送也不会回车")
    Log("已标记待发送（ready）")
}

FinishSend() {
    global phase
    if (phase != "proc")
        return
    SetPhase("idle")
    Log("手动发送完成，回到待命")
}

; 前台窗口还是不是开始录音那一个
WindowStillTarget() {
    global startWin
    if (!startWin)
        return false
    return (WinExist("A") = startWin)
}

DoEnter() {
    global enterLeft, phase

    ; 中途被取消或复位过，就别再补回车
    if (phase != "proc")
        return

    if (!WindowStillTarget()) {
        Log("前台窗口已切换，跳过回车，避免误操作")
        enterLeft := 0
        SetPhase("idle")
        return
    }

    cfg := ReadEnterCfg()
    SendEnterOnce()

    enterLeft -= 1
    Log("回车，还剩 " enterLeft " 次")

    if (enterLeft > 0) {
        SetTimer(DoEnter, -cfg.delay)
    } else {
        SetPhase("idle")
        Log("回车完成，回到待命")
    }
}

SendEnterOnce() {
    if (!WindowStillTarget()) {
        Log("前台窗口已切换，本次回车取消")
        return
    }
    DllCall("keybd_event", "UChar", 0x0D, "UChar", 0x1C, "UInt", 0, "UPtr", 0)   ; 回车按下
    Sleep 25
    DllCall("keybd_event", "UChar", 0x0D, "UChar", 0x1C, "UInt", 2, "UPtr", 0)   ; 回车抬起
}

SendWeChat() {
    global suppressUntil
    ; 记下这串键是自己的：万一以后加回监听，也不会被当成你手按的
    suppressUntil := A_TickCount + 1200
    DllCall("keybd_event", "UChar", 0xA2, "UChar", 0x1D, "UInt", 0, "UPtr", 0)   ; LCtrl 按下
    DllCall("keybd_event", "UChar", 0xA0, "UChar", 0x2A, "UInt", 0, "UPtr", 0)   ; LShift 按下
    Sleep 30
    DllCall("keybd_event", "UChar", 0x5B, "UChar", 0x5B, "UInt", 0, "UPtr", 0)   ; LWin 按下
    Sleep 60
    DllCall("keybd_event", "UChar", 0x5B, "UChar", 0x5B, "UInt", 2, "UPtr", 0)   ; LWin 抬起
    Sleep 20
    DllCall("keybd_event", "UChar", 0xA0, "UChar", 0x2A, "UInt", 2, "UPtr", 0)   ; LShift 抬起
    DllCall("keybd_event", "UChar", 0xA2, "UChar", 0x1D, "UInt", 2, "UPtr", 0)   ; LCtrl 抬起
}

; ============================================================
; 关于「在电脑上自己按快捷键」这件事，本脚本不监听。
;
; 试过三种办法想让脚本听到你按的 Ctrl+Win+Shift（热键 ~^#+、
; 只听 Win 键 ~LWin、每 80ms 轮询按键状态），结论是：这类纯修饰键
; 组合在 AutoHotkey 里注册不稳定，同一份代码有时能听到、有时完全听不到，
; 而且听错一次就会把相位改成「正在录音」，接着就可能往错的窗口回车 ——
; 风险大于收益，所以整段拿掉了。
;
; 因此规则很简单：状态以电脑端为准，手机只负责显示和点按。
; 你要是在电脑上自己按了快捷键，手机上的显示就会跟不上 —— 这时点手机上的
; 「取消这次」把它拉回待命就行，那个按钮只改状态、绝不碰输入法。
; ============================================================
