#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook
InstallKeybdHook(true, true)

; ============================================================
; 手机按钮 -> 输入法语音输入（默认微信：Ctrl+Win+Shift 切换式）+ 自动回车
;
; 交互：
;   第 1 次点按钮：开始录音
;   第 2 次点按钮：结束录音，然后连按 3 次回车（每次间隔 1.2 秒）
;
; 为什么按 3 次：文字越长识别越慢，按一次太早会落空。
; 微信里空回车不会发送，所以多按几次无害，总能撞上文字上屏的那一刻。
;
; 想换成豆包输入法（右 Alt）时：
;   把 SendWeChat() 里的按键序列换成右 Alt：
;   按下 DllCall("keybd_event","UChar",0xA5,"UChar",0x38,"UInt",0,"UPtr",0)
;   抬起 DllCall("keybd_event","UChar",0xA5,"UChar",0x38,"UInt",2,"UPtr",0)
;
; 注意：AHK v2 没有 FileWrite 函数，写文件要用 FileOpen(...).Write(...)。
; ============================================================

flagPath  := A_ScriptDir "\trigger.flag"
statePath := A_ScriptDir "\state.txt"
logPath   := A_ScriptDir "\ahk.log"

recording := false
lastHit   := 0
enterLeft := 0

if FileExist(statePath) {
    try recording := (Trim(FileRead(statePath, "UTF-8")) = "1")
}

SetTimer(WatchFlag, 80)

WatchFlag() {
    global flagPath, statePath, logPath, recording, lastHit, enterLeft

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
        enterLeft := 3
        SetTimer(DoEnter, -1200)
        try FileAppend(FormatTime(, "HH:mm:ss") "  结束录音`n", logPath, "UTF-8")
    } else {
        recording := true
        WriteState("1")
        try FileAppend(FormatTime(, "HH:mm:ss") "  开始录音`n", logPath, "UTF-8")
    }
}

WriteState(v) {
    global statePath
    try {
        f := FileOpen(statePath, "w", "UTF-8")
        f.Write(v)
        f.Close()
    }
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

DoEnter() {
    global logPath, enterLeft

    DllCall("keybd_event", "UChar", 0x0D, "UChar", 0x1C, "UInt", 0, "UPtr", 0)   ; 回车按下
    Sleep 25
    DllCall("keybd_event", "UChar", 0x0D, "UChar", 0x1C, "UInt", 2, "UPtr", 0)   ; 回车抬起

    enterLeft -= 1
    try FileAppend(FormatTime(, "HH:mm:ss") "  回车，还剩 " enterLeft " 次`n", logPath, "UTF-8")

    if (enterLeft > 0)
        SetTimer(DoEnter, -1200)
}
