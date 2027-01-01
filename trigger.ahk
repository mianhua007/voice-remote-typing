#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook
InstallKeybdHook(true, true)

; ============================================================
; 手机按钮 -> 输入法语音输入（默认微信：Ctrl+Win+Shift 切换式）+ 自动回车
;
; 交互：
;   第 1 次点按钮：记录当前前台窗口，开始录音
;   第 2 次点按钮：结束录音
;       自动模式：连按 3 次回车（每次间隔 1.2 秒）
;       手动模式：不回车，等手机上再点一次「发送」
;
; 为什么按 3 次：文字越长识别越慢，按一次太早会落空。
; 微信里空回车不会发送，所以多按几次无害。
;
; 安全约束：
;   只有前台窗口还是「开始录音时那个窗口」，才会发回车。
;   中途切窗口就跳过，避免把回车打到别的程序里。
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

; 把自身 PID 写出去，停止脚本只认这个进程，不会误杀别的 AutoHotkey
try {
    f := FileOpen(pidPath, "w", "UTF-8")
    f.Write(DllCall("GetCurrentProcessId"))
    f.Close()
}

recording := false
startWin  := 0
lastHit   := 0
enterLeft := 0

if FileExist(statePath) {
    try recording := (Trim(FileRead(statePath, "UTF-8")) = "1")
}

Log("脚本已启动，PID=" DllCall("GetCurrentProcessId"))
SetTimer(WatchFlag, 80)
SetTimer(WatchSend, 120)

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

WatchFlag() {
    global flagPath, recording, lastHit, enterLeft, startWin

    if !FileExist(flagPath)
        return

    try FileDelete(flagPath)

    now := A_TickCount
    if (now - lastHit < 600)
        return
    lastHit := now

    SendWeChat()

    if (recording) {
        recording := false
        WriteState("0")
        enterLeft := 0
        if (ReadMode() = "auto") {
            enterLeft := 3
            SetTimer(DoEnter, -1200)
            Log("结束录音（自动发送）")
        } else {
            Log("结束录音（手动模式，等待发送指令）")
        }
    } else {
        startWin := WinExist("A")
        recording := true
        WriteState("1")
        Log("开始录音，目标窗口 " startWin)
    }
}

; 手动模式：页面点「发送」时写 send.flag
WatchSend() {
    global sendPath
    if !FileExist(sendPath)
        return
    try FileDelete(sendPath)
    Log("收到手动发送指令")
    SendEnterOnce()
    Log("手动发送已执行")
}

; 前台窗口还是不是开始录音那一个
WindowStillTarget() {
    global startWin
    if (!startWin)
        return true
    return (WinExist("A") = startWin)
}

DoEnter() {
    global enterLeft

    if (!WindowStillTarget()) {
        Log("前台窗口已切换，跳过回车，避免误操作")
        enterLeft := 0
        return
    }

    SendEnterOnce()

    enterLeft -= 1
    Log("回车，还剩 " enterLeft " 次")

    if (enterLeft > 0)
        SetTimer(DoEnter, -1200)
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
