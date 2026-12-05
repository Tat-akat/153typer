;=====================================================================
;  153代打  /  153Typer  v1.5.3
;
;  把剪贴板里的文字按 N 个字一批送进当前窗口，不走剪贴板粘贴、不逐键敲。
;
;  通道：
;     emsg      EM_REPLACESEL，一条消息把整块字塞进编辑框（最接近“一次上屏”）
;     imechar   WM_IME_CHAR，逐字发「输入法提交了一个字符」
;     wmchar    WM_CHAR，字符消息
;     key       SendInput，键盘级直投（最兼容，但中文输入法会截走 ASCII 字母）
;     auto      默认：按控件类型挑一条能用的，进不去就自动降级
;
;  双击 = 图形界面；带参数 = 命令行（参数见 --help）。
;  依赖：AutoHotkey v1.1。无第三方库、无数据文件。
;=====================================================================
#NoEnv
#Persistent
#SingleInstance Force
#MaxThreadsPerHotkey 1
SendMode Input
SetBatchLines -1
ListLines Off
SetWorkingDir %A_ScriptDir%
FileEncoding, UTF-8-RAW
SetTitleMatchMode, 2

global APPNAME    := "153代打"
global APPVERSION := "v1.5.3"
global INIFILE    := A_ScriptDir . "\153代打.ini"
global LOGFILE    := A_ScriptDir . "\153代打.log"
global OUTFILE    := A_ScriptDir . "\153代打_out.txt"

global HK1    := ""
global HK2    := ""
global STATUS := ""
global ISGUI  := false

; 控件变量必须是全局，否则 Gui 命令会报 “control's variable must be global”
global CtlHk, CtlHkStop, CtlChunk, CtlChunkDelay, CtlCharDelay, CtlEngine, CtlClip, CtlStatus

global CFG    := {}
global ABORT  := false
global TYPING := false
global TARGET := 0
global CURENG := ""

Main()
return

;=====================================================================
;  入口
;=====================================================================
Main() {
    ; 带参数 = 命令行；双击（无参数）= 图形界面
    if (A_Args.Length() > 0) {
        RunCli()
        return
    }
    StartGui()
}

RunCli() {
    ParseArgs()

    if (CFG.help) {
        ShowHelp()
        ExitApp
    }

    if (CFG.hotkey) {
        CFG.hkStart := CFG.hkStart
        RegisterHotkeys(CFG.hkStart, CFG.hkStop)
        trayText := APPNAME . "  |  " . CFG.hkStart . " 输入   " . CFG.hkStop . " 中止"
        Menu, Tray, Tip, %trayText%
        hotMsg := "已常驻：" . CFG.hkStart . " 输入剪贴板内容，" . CFG.hkStop . " 中止"
        TrayTip, %APPNAME%, %hotMsg%, 6
        LogLine("常驻模式已启动：" . CFG.hkStart . " / " . CFG.hkStop)
        return
    }

    if (CFG.probe) {
        Probe()
        ExitApp
    }

    text := GetInputText()
    if (text = "") {
        LogLine("没有可输入的内容：请给文本参数、--file=路径 或 --clip")
        ExitApp
    }

    if (CFG.dryrun) {
        DryRun(text)
        ExitApp
    }

    StartTyping(text)
    ExitApp
}

;=====================================================================
;  参数
;=====================================================================
InitConfig() {
    global CFG

    CFG.engine     := "auto"
    CFG.chunk      := 10
    CFG.charDelay  := 0
    CFG.chunkDelay := 120
    CFG.countdown  := 3
    CFG.smart      := true
    CFG.verify     := true
    CFG.dryrun     := false
    CFG.probe      := false
    CFG.hotkey     := false
    CFG.hkStart    := "^!v"
    CFG.hkStop     := "^!x"
    CFG.hwnd       := 0
    CFG.file       := ""
    CFG.text       := ""
    CFG.useClip    := false
    CFG.help       := false
    CFG.out        := ""
}

ParseArgs() {
    global CFG

    InitConfig()

    i := 1
    while (i <= A_Args.Length()) {
        a := A_Args[i]
        if (SubStr(a, 1, 2) = "--") {
            key := SubStr(a, 3)
            val := ""
            p := InStr(key, "=")
            if (p > 0) {
                val := SubStr(key, p + 1)
                key := SubStr(key, 1, p - 1)
            }
            StringLower, key, key

            if (key = "engine")
                CFG.engine := val
            else if (key = "chunk")
                CFG.chunk := ToInt(val, 10)
            else if (key = "char-delay")
                CFG.charDelay := ToInt(val, 0)
            else if (key = "chunk-delay")
                CFG.chunkDelay := ToInt(val, 120)
            else if (key = "countdown")
                CFG.countdown := ToInt(val, 3)
            else if (key = "no-verify")
                CFG.verify := false
            else if (key = "no-smart")
                CFG.smart := false
            else if (key = "dry-run" || key = "dryrun")
                CFG.dryrun := true
            else if (key = "probe")
                CFG.probe := true
            else if (key = "hotkey")
                CFG.hotkey := true
            else if (key = "hk-start")
                CFG.hkStart := val
            else if (key = "hk-stop")
                CFG.hkStop := val
            else if (key = "hwnd")
                CFG.hwnd := ToHex(val)
            else if (key = "file")
                CFG.file := val
            else if (key = "clip")
                CFG.useClip := true
            else if (key = "out")
                CFG.out := val
            else if (key = "help" || key = "h" || key = "?")
                CFG.help := true
            else
                LogLine("忽略未知参数：" . a)
        } else {
            CFG.text .= (CFG.text = "" ? "" : " ") . a
        }
        i++
    }

    if (CFG.chunk < 1)
        CFG.chunk := 1
    if (CFG.chunk > 1000)
        CFG.chunk := 1000
    if (CFG.engine = "")
        CFG.engine := "auto"

    engLow := CFG.engine
    StringLower, engLow, engLow
    CFG.engine := engLow
}

ShowHelp() {
    msg =
    ( Join`r`n
    153代打 / 153Typer v1.0 —— 整块文字送进目标窗口

    用法： 153代打.exe [选项] "要输入的文字"
           不带参数启动 = 图形界面

    送字方式
      --engine=auto      默认。能回读的控件先 EM_REPLACESEL，进不去自动降级
      --engine=emsg      EM_REPLACESEL：一条消息把整块 N 个字塞进去
      --engine=imechar   WM_IME_CHAR：逐字发「输入法提交字符」，中间不停顿
      --engine=wmchar    WM_CHAR：字符消息
      --engine=key       SendInput：键盘级直投，最兼容
      --engine=ime       WM_IME_COMPOSITION 注入（仅老式 IMM32 输入法有效）

    节奏
      --chunk=10         一次送多少字（核心参数，标点不计入）
      --char-delay=0     同一块内字符间隔毫秒，0=一口气发完
      --chunk-delay=120  块与块之间毫秒
      --countdown=3      开始前倒计时秒（留时间切窗口）

    输入来源
      --file=路径        从 UTF-8 文本文件读
      --clip             从剪贴板读
      "文本"             直接写在命令行

    其它
      --hotkey           常驻：Ctrl+Alt+V 送剪贴板内容，Ctrl+Alt+X 中止
      --hk-start=^!v     自定义启动热键
      --hk-stop=^!x      自定义中止热键
      --hwnd=0x1234      指定接收文字的窗口句柄
      --dry-run          只输出分块方案，不发送
      --probe            探测当前焦点控件、建议引擎
      --no-verify        关闭回读校验
      --no-smart         不按标点断块

    运行中按 Esc 立即中止。
    )

    MsgBox, 0, 153代打 帮助, %msg%
}

;=====================================================================
;  输入来源
;=====================================================================
GetInputText() {
    global CFG

    if (CFG.text != "")
        return CFG.text

    if (CFG.file != "") {
        if !FileExist(CFG.file) {
            LogLine("文件不存在：" . CFG.file)
            return ""
        }
        srcFile := CFG.file
        FileRead, t, %srcFile%
        return Trim(t, " `t`r`n" . Chr(0xFEFF))
    }

    if (Clipboard != "") {
        LogLine("使用剪贴板内容，共 " . StrLen(Clipboard) . " 字")
        return Clipboard
    }

    return ""
}

;=====================================================================
;  分块：按正文字数切，标点跟着前一块走
;=====================================================================
SplitChunks(text, n, smart) {
    out := []
    text := StrReplace(text, "`r`n", "`n")
    text := StrReplace(text, "`r", "`n")
    punct := "，。！？；：、…,.!?;:）)》”’"

    paras := StrSplit(text, "`n")
    pcount := paras.Length()

    for idx, para in paras {
        if (para = "") {
            ; 空行也是一个字符，挂到上一块尾巴
            if (idx < pcount) {
                if (out.Length() > 0) {
                    last := out.Length()
                    out[last] := out[last] . "`n"
                } else {
                    out.Push("`n")
                }
            }
            continue
        }

        before := out.Length()
        len := StrLen(para)
        buf := ""
        cnt := 0
        i := 1
        while (i <= len) {
            ch := SubStr(para, i, 1)
            buf .= ch
            if !InStr(punct, ch)
                cnt++

            if (cnt >= n) {
                ; 别把一个代理对（emoji）切两半
                if (i < len && IsHighSurrogate(ch)) {
                    buf .= SubStr(para, i + 1, 1)
                    i++
                } else if (i < len && InStr(punct, SubStr(para, i + 1, 1))) {
                    buf .= SubStr(para, i + 1, 1)
                    i++
                }
                out.Push(buf)
                buf := ""
                cnt := 0
                i++
                continue
            }
            if (smart && InStr(punct, ch) && cnt > 0 && cnt * 2 >= n) {
                out.Push(buf)
                buf := ""
                cnt := 0
            }
            i++
        }
        if (buf != "")
            out.Push(buf)

        ; 段落结尾的换行要保留，跟着这一块一起送
        if (idx < pcount && out.Length() > before) {
            last := out.Length()
            out[last] := out[last] . "`n"
        }
    }

    return out
}

IsHighSurrogate(ch) {
    if (StrLen(ch) = 0)
        return false
    c := Ord(ch)
    return (c >= 0xD800 && c <= 0xDBFF)
}

;=====================================================================
;  dry-run / probe
;=====================================================================
DryRun(text) {
    global CFG, OUTFILE

    CFG.out := CFG.out ? CFG.out : OUTFILE
    outFile := CFG.out
    FileDelete, %outFile%

    chunks := SplitChunks(text, CFG.chunk, CFG.smart)
    total  := chunks.Length()

    LogLine("===== 分块方案 =====")
    LogLine("引擎 " . CFG.engine . " / 每块 " . CFG.chunk . " 字 / 共 " . StrLen(text) . " 字 " . total . " 块")
    LogLine("")

    Loop, % total {
        c := chunks[A_Index]
        LogLine("[" . Format("{:02}", A_Index) . "] " . c)
    }

    LogLine("")
    LogLine("===== 完 =====")
    ShowTip("ImeType：方案已写入 " . CFG.out)
    Sleep, 600
    ShowTip("")
}

Probe() {
    global CFG, OUTFILE

    CFG.out := CFG.out ? CFG.out : OUTFILE
    outFile := CFG.out
    FileDelete, %outFile%

    hwnd := GetFocusHwnd()
    fg   := DllCall("GetForegroundWindow", "Ptr")
    cls  := WinClass(hwnd)

    LogLine("===== 环境探测 =====")
    LogLine("前台窗口 0x" . Format("{:X}", fg) . "   类名 " . WinClass(fg))
    LogLine("焦点控件 0x" . Format("{:X}", hwnd) . "   类名 " . cls)
    LogLine("可回读长度：" . TextLen(hwnd) . "（-1 = 不是标准编辑框，无法校验）")

    himc := DllCall("imm32\ImmGetContext", "Ptr", hwnd, "Ptr")
    if himc {
        VarSetCapacity(d, 512, 0)
        r := DllCall("imm32\ImmGetDescriptionW", "Ptr", himc, "Ptr", &d, "UInt", 256, "UInt")
        LogLine("IMM32 上下文：有，输入法 " . (r > 0 ? StrGet(&d, 256, "UTF-16") : "(无名称，多半是 TSF 输入法)"))
        DllCall("imm32\ImmReleaseContext", "Ptr", hwnd, "Ptr", himc)
    } else {
        LogLine("IMM32 上下文：无")
    }

    LogLine("建议引擎：" . PickEngine(hwnd))
    LogLine("===== 完 =====")

    ShowTip("ImeType：探测结果已写入 " . CFG.out)
    Sleep, 800
    ShowTip("")
}

;=====================================================================
;  主流程
;=====================================================================
StartTyping(text, hwndOverride := 0, skipWait := false) {
    global CFG, TARGET, TYPING, ABORT, CURENG

    if (TYPING)
        return

    chunks := SplitChunks(text, CFG.chunk, CFG.smart)
    total  := chunks.Length()
    if (total = 0)
        return

    if (CFG.countdown > 0 && !skipWait) {
        Loop, % CFG.countdown {
            left := CFG.countdown - A_Index + 1
            ShowTip("ImeType： " . left . " 秒后开始（Esc 取消）")
            Sleep, 1000
        }
    }

    TARGET := hwndOverride ? hwndOverride : (CFG.hwnd ? CFG.hwnd : GetFocusHwnd())
    if !TARGET {
        ShowTip("")
        LogLine("找不到目标窗口，已取消")
        return
    }

    ABORT  := false
    TYPING := true
    CURENG := ""
    ShowTip("")

    RunChunks(chunks, TARGET)

    TYPING := false
    CURENG := ""
}

RunChunks(chunks, hwnd) {
    global CFG, CURENG

    if (CURENG = "") {
        CURENG := PickEngine(hwnd)
        LogLine("目标 0x" . Format("{:X}", hwnd) . "  类名 " . WinClass(hwnd) . "  引擎 " . CURENG)
    }

    total := chunks.Length()
    done  := 0
    t0    := A_TickCount

    LogLine("开始：共 " . total . " 块")

    Loop, % total {
        if (ABORT || GetKeyState("Esc", "P")) {
            LogLine("已被用户中止，停在第 " . A_Index . " 块")
            break
        }

        c := chunks[A_Index]
        ShowTip("ImeType： " . A_Index . "/" . total . "  " . c)

        before := TextLen(hwnd)
        SendWith(CURENG, hwnd, c)
        Pause(CFG.chunkDelay)

        ; 回读校验：没进字就换一种方式把这一块补上
        if (CFG.verify && before >= 0) {
            after := TextLen(hwnd)
            ; 变短说明是外部改动（被清空/被替换），不是我们没送进去，别误降级
            if (after - before < StrLen(c) && after >= before) {
                nxt := NextEngine(CURENG, hwnd)
                landed := after - before
                if (nxt != CURENG) {
                    LogLine("[降级] " . CURENG . " 只进了 " . landed . "/" . StrLen(c) . " 字，改用 " . nxt)
                    CURENG := nxt
                } else {
                    LogLine("[补发] " . CURENG . " 只进了 " . landed . "/" . StrLen(c) . " 字")
                }

                rest := (landed <= 0) ? c : MissingPart(hwnd, c)
                if (rest != "") {
                    SendWith(CURENG, hwnd, rest)
                    Pause(CFG.chunkDelay)
                } else {
                    LogLine("[跳过重发] 已落地部分拼不出剩余，避免重复：" . c)
                }
            }
        }

        done++
    }

    ShowTip("")
    secs := Round((A_TickCount - t0) / 1000, 1)
    LogLine("结束：完成 " . done . "/" . total . " 块，引擎 " . CURENG . "，用时 " . secs . " 秒")
}

;=====================================================================
;  引擎选择
;=====================================================================
PickEngine(hwnd) {
    global CFG

    if (CFG.engine != "auto")
        return CFG.engine

    ; 标准编辑框：先试一条消息进整块；否则键盘直投（唯一有保证的方式）
    if (IsEditLike(hwnd))
        return "emsg"
    return "key"
}

NextEngine(cur, hwnd) {
    if (cur = "emsg")
        return "imechar"
    if (cur = "imechar")
        return IsEditLike(hwnd) ? "wmchar" : "key"
    if (cur = "wmchar")
        return "key"
    return cur
}

SendWith(eng, hwnd, text) {
    ; Tab 只有 EM_REPLACESEL 能原样插进编辑框，字符消息会被控件吞掉
    if (InStr(text, "`t") && IsEditLike(hwnd))
        eng := "emsg"

    if (eng = "emsg")
        SendByEmsg(hwnd, text)
    else if (eng = "imechar")
        SendByImeChar(hwnd, text)
    else if (eng = "wmchar")
        SendByWmChar(hwnd, text)
    else if (eng = "ime")
        SendByImeComposition(hwnd, text)
    else
        SendByKey(text)
}

;=====================================================================
;  引擎 1：EM_REPLACESEL —— 一条消息进整块
;=====================================================================
SendByEmsg(hwnd, text) {
    text := StrReplace(text, "`n", "`r`n")
    VarSetCapacity(buf, (StrLen(text) + 1) * 2, 0)
    StrPut(text, &buf, "UTF-16")
    ; wParam=1 表示这次替换可以 Ctrl+Z 撤销
    DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x00C2, "Ptr", 1, "Ptr", &buf, "Ptr")
}

;=====================================================================
;  引擎 2：WM_IME_CHAR —— 「输入法提交了一个字符」
;=====================================================================
SendByImeChar(hwnd, text) {
    global CFG

    Loop, % StrLen(text) {
        if (ABORT || GetKeyState("Esc", "P"))
            return
        ch := SubStr(text, A_Index, 1)
        code := (ch = "`n") ? 13 : Ord(ch)
        DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x0286, "UPtr", code, "Ptr", 1, "Ptr")
        if (CFG.charDelay > 0)
            Pause(CFG.charDelay)
    }
}

;=====================================================================
;  引擎 3：WM_CHAR
;=====================================================================
SendByWmChar(hwnd, text) {
    global CFG

    Loop, % StrLen(text) {
        if (ABORT || GetKeyState("Esc", "P"))
            return
        ch := SubStr(text, A_Index, 1)
        code := (ch = "`n") ? 13 : Ord(ch)
        DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x0102, "UPtr", code, "Ptr", 1, "Ptr")
        if (CFG.charDelay > 0)
            Pause(CFG.charDelay)
    }
}

;=====================================================================
;  引擎 4：SendInput 键盘直投
;=====================================================================
SendByKey(text) {
    global CFG, TARGET

    ; 键盘模拟只会打到前台焦点窗口，目标没焦点就坚决不发，否则会打进别的程序
    fg := GetFocusHwnd()
    if (TARGET && fg != TARGET && !DllCall("IsChild", "Ptr", TARGET, "Ptr", fg, "UInt")) {
        LogLine("[跳过] 目标没有焦点，键盘模拟会打到别的窗口")
        return
    }

    Loop, % StrLen(text) {
        if (ABORT || GetKeyState("Esc", "P"))
            return
        ch := SubStr(text, A_Index, 1)
        code := (ch = "`n") ? 13 : Ord(ch)
        SendUnicodeChar(code)
        if (CFG.charDelay > 0)
            Pause(CFG.charDelay)
    }
}

; 直接投 KEYEVENTF_UNICODE：不经过键盘布局和输入法，ASCII 不会被改成全角
SendUnicodeChar(code) {
    static SZ := (A_PtrSize = 8) ? 40 : 28
    static KI := (A_PtrSize = 8) ? 8 : 4

    VarSetCapacity(inp, SZ * 2, 0)

    NumPut(1, inp, 0, "UInt")
    NumPut(0, inp, KI + 0, "UShort")
    NumPut(code, inp, KI + 2, "UShort")
    NumPut(0x0004, inp, KI + 4, "UInt")

    off := SZ
    NumPut(1, inp, off + 0, "UInt")
    NumPut(0, inp, off + KI + 0, "UShort")
    NumPut(code, inp, off + KI + 2, "UShort")
    NumPut(0x0006, inp, off + KI + 4, "UInt")

    DllCall("user32\SendInput", "UInt", 2, "Ptr", &inp, "Int", SZ)
}

;=====================================================================
;  引擎 5：WM_IME_COMPOSITION 注入（仅老式 IMM32 输入法有效）
;=====================================================================
SendByImeComposition(hwnd, text) {
    himc := DllCall("imm32\ImmGetContext", "Ptr", hwnd, "Ptr")
    if !himc
        return

    bytes := StrLen(text) * 2
    DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x010A, "Ptr", 0, "Ptr", 0, "Ptr")
    DllCall("imm32\ImmSetCompositionStringW", "Ptr", himc, "UInt", 0x0008
          , "WStr", text, "UInt", bytes, "Ptr", 0, "UInt", 0, "Int")
    DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x010F, "Ptr", 0, "Ptr", 0x0800, "Ptr")
    DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x010D, "Ptr", 0, "Ptr", 0, "Ptr")
    DllCall("imm32\ImmReleaseContext", "Ptr", hwnd, "Ptr", himc)
}

;=====================================================================
;  控件能力探测
;=====================================================================
GetFocusHwnd() {
    hwndFg := DllCall("GetForegroundWindow", "Ptr")
    if !hwndFg
        return 0

    tid := DllCall("GetWindowThreadProcessId", "Ptr", hwndFg, "Ptr", 0, "UInt")
    cb  := (A_PtrSize = 8) ? 72 : 48
    VarSetCapacity(gti, cb, 0)
    NumPut(cb, gti, 0, "UInt")

    if !DllCall("GetGUIThreadInfo", "UInt", tid, "Ptr", &gti, "UInt")
        return hwndFg

    off := (A_PtrSize = 8) ? 16 : 12
    h := NumGet(gti, off, "Ptr")
    return h ? h : hwndFg
}

WinClass(h) {
    if !h
        return ""
    VarSetCapacity(cn, 512, 0)
    DllCall("GetClassNameW", "Ptr", h, "Ptr", &cn, "Int", 256)
    return StrGet(&cn, 256, "UTF-16")
}

IsEditLike(hwnd) {
    cls := WinClass(hwnd)
    StringLower, cls, cls
    return (SubStr(cls, 1, 4) = "edit" || SubStr(cls, 1, 8) = "richedit" || SubStr(cls, 1, 6) = "rchedit")
}

; 标准编辑框才读得准；别的窗口 WM_GETTEXTLENGTH 返回的是标题长度
TextLen(hwnd) {
    if !hwnd
        return -1
    if !IsEditLike(hwnd)
        return -1

    res := 0
    r := DllCall("user32\SendMessageTimeoutW", "Ptr", hwnd, "UInt", 0x000E, "Ptr", 0, "Ptr", 0
              , "UInt", 0x0003, "UInt", 150, "Ptr*", res, "Ptr")
    if !r
        return -1
    if (res < 0)
        return -1
    return res
}

; 读回编辑框全文（只有标准编辑框能用）
ReadText(hwnd) {
    if !IsEditLike(hwnd)
        return ""

    len := TextLen(hwnd)
    if (len <= 0 || len > 200000)
        return ""

    VarSetCapacity(buf, (len + 1) * 2, 0)
    DllCall("user32\SendMessageW", "Ptr", hwnd, "UInt", 0x000D, "Ptr", len + 1, "Ptr", &buf, "Ptr")
    return StrGet(&buf, len, "UTF-16")
}

; 一块只进去了前几个字时，算出还差哪一段，避免整块重发造成重复
MissingPart(hwnd, chunk) {
    full := ReadText(hwnd)
    if (full = "")
        return ""

    clen := StrLen(chunk)
    if (clen = 0)
        return ""

    tail := SubStr(full, -clen + 1)
    k := StrLen(tail)
    while (k >= 1) {
        if (SubStr(tail, -k + 1) = SubStr(chunk, 1, k))
            return SubStr(chunk, k + 1)
        k--
    }
    return ""
}

;=====================================================================
;  图形界面
;=====================================================================
StartGui() {
    global APPNAME, APPVERSION, ISGUI, CFG

    ISGUI := true
    InitConfig()
    LoadSettings()
    BuildGui()
    ApplyConfigToGui()
    RegisterHotkeys(CFG.hkStart, CFG.hkStop)

    Menu, Tray, Add, 显示面板, ShowPanel
    Menu, Tray, Default, 显示面板
    Menu, Tray, Add, 退出, TrayExit
    trayTip := APPNAME . " " . APPVERSION
    Menu, Tray, Tip, %trayTip%

    SetStatus("就绪。点“开始输入”后 3 秒内切到目标窗口；也可以直接用快捷键。")
    RefreshClip()
    Gui, Show, w484 h304, %APPNAME% %APPVERSION%
}

BuildGui() {
    Gui, +LastFound
    Gui, Font, s10, Microsoft YaHei UI

    Gui, Add, Text, x16 y18 w62, 快捷键
    Gui, Add, Hotkey, x82 y14 w150 vCtlHk
    Gui, Add, Text, x244 y18 w54, 停止键
    Gui, Add, Hotkey, x302 y14 w110 vCtlHkStop

    Gui, Add, Text, x16 y52 w62, 每批字数
    Gui, Add, Edit, x82 y48 w50 vCtlChunk number
    Gui, Add, UpDown, Range1-1000, 10

    Gui, Add, Text, x144 y52 w54, 块间隔
    Gui, Add, Edit, x202 y48 w50 vCtlChunkDelay number
    Gui, Add, UpDown, Range0-5000, 120

    Gui, Add, Text, x264 y52 w60, 字符间隔
    Gui, Add, Edit, x328 y48 w50 vCtlCharDelay number
    Gui, Add, UpDown, Range0-1000, 0

    Gui, Add, Text, x16 y86 w62, 发送方式
    Gui, Add, DropDownList, x82 y82 w180 vCtlEngine, 自动（推荐）|编辑框消息|输入法字符|字符消息|键盘模拟

    Gui, Add, Text, x276 y86 w190 vCtlClip, 剪贴板：0 字

    Gui, Add, Button, x16 y120 w100 h30 gOnStartBtn Default, 开始输入
    Gui, Add, Button, x124 y120 w68 h30 gOnStopBtn, 停止
    Gui, Add, Button, x200 y120 w68 h30 gOnSaveBtn, 保存
    Gui, Add, Button, x276 y120 w68 h30 gOnCloseBtn, 收起

    Gui, Add, Edit, x16 y162 w452 h104 ReadOnly vCtlStatus
    Gui, Font, s8 cGray
    Gui, Add, Text, x16 y276 w452, 运行中按 Esc 或停止键中止；“收起”只是隐藏窗口，托盘图标可再打开。
}

ApplyConfigToGui() {
    global CFG

    v := CFG.hkStart
    GuiControl, , CtlHk, %v%
    v := CFG.hkStop
    GuiControl, , CtlHkStop, %v%
    v := CFG.chunk
    GuiControl, , CtlChunk, %v%
    v := CFG.chunkDelay
    GuiControl, , CtlChunkDelay, %v%
    v := CFG.charDelay
    GuiControl, , CtlCharDelay, %v%

    idx := 1
    if (CFG.engine = "emsg")
        idx := 2
    else if (CFG.engine = "imechar")
        idx := 3
    else if (CFG.engine = "wmchar")
        idx := 4
    else if (CFG.engine = "key")
        idx := 5
    GuiControl, Choose, CtlEngine, %idx%
}

ReadControls() {
    global CFG

    Gui, Submit, NoHide

    CFG.hkStart := CtlHk
    CFG.hkStop  := CtlHkStop

    n := CtlChunk + 0
    if (n < 1)
        n := 1
    if (n > 1000)
        n := 1000
    CFG.chunk := n

    n := CtlChunkDelay + 0
    if (n < 0)
        n := 0
    CFG.chunkDelay := n

    n := CtlCharDelay + 0
    if (n < 0)
        n := 0
    CFG.charDelay := n

    GuiControlGet, es, , CtlEngine
    if (es = "编辑框消息")
        CFG.engine := "emsg"
    else if (es = "输入法字符")
        CFG.engine := "imechar"
    else if (es = "字符消息")
        CFG.engine := "wmchar"
    else if (es = "键盘模拟")
        CFG.engine := "key"
    else
        CFG.engine := "auto"
}

SetStatus(s) {
    global STATUS, ISGUI

    STATUS := s
    if ISGUI
        GuiControl, , CtlStatus, %s%
}

RefreshClip() {
    t := Clipboard
    n := StrLen(t)
    txt := "剪贴板：" . n . " 字"
    GuiControl, , CtlClip, %txt%
}

LoadSettings() {
    global CFG, INIFILE

    if !FileExist(INIFILE)
        return

    def := CFG.hkStart
    IniRead, out, %INIFILE%, main, hotkey, %def%
    CFG.hkStart := out

    def := CFG.hkStop
    IniRead, out, %INIFILE%, main, stophotkey, %def%
    CFG.hkStop := out

    def := CFG.chunk
    IniRead, out, %INIFILE%, main, chunk, %def%
    CFG.chunk := out + 0

    def := CFG.chunkDelay
    IniRead, out, %INIFILE%, main, chunkdelay, %def%
    CFG.chunkDelay := out + 0

    def := CFG.charDelay
    IniRead, out, %INIFILE%, main, chardelay, %def%
    CFG.charDelay := out + 0

    def := CFG.engine
    IniRead, out, %INIFILE%, main, engine, %def%
    CFG.engine := out

    def := CFG.countdown
    IniRead, out, %INIFILE%, main, countdown, %def%
    CFG.countdown := out + 0
}

SaveSettings() {
    global CFG, INIFILE

    v := CFG.hkStart
    IniWrite, %v%, %INIFILE%, main, hotkey
    v := CFG.hkStop
    IniWrite, %v%, %INIFILE%, main, stophotkey
    v := CFG.chunk
    IniWrite, %v%, %INIFILE%, main, chunk
    v := CFG.chunkDelay
    IniWrite, %v%, %INIFILE%, main, chunkdelay
    v := CFG.charDelay
    IniWrite, %v%, %INIFILE%, main, chardelay
    v := CFG.engine
    IniWrite, %v%, %INIFILE%, main, engine
    v := CFG.countdown
    IniWrite, %v%, %INIFILE%, main, countdown
}

RegisterHotkeys(hkStart, hkStop) {
    global HK1, HK2

    if (HK1 != "") {
        Hotkey, %HK1%, , Off
        HK1 := ""
    }
    if (HK2 != "") {
        Hotkey, %HK2%, , Off
        HK2 := ""
    }

    if (hkStart != "") {
        Hotkey, %hkStart%, OnHotkeyStart
        if ErrorLevel
            LogLine("热键注册失败（可能被占用）：" . hkStart)
        else
            HK1 := hkStart
    }

    if (hkStop != "" && hkStop != hkStart) {
        Hotkey, %hkStop%, OnHotkeyStop
        if ErrorLevel
            LogLine("热键注册失败（可能被占用）：" . hkStop)
        else
            HK2 := hkStop
    }
}

IsOwnWindow(h) {
    global APPNAME

    if !h
        return false

    root := DllCall("GetAncestor", "Ptr", h, "UInt", 2, "Ptr")
    return (root = WinExist(APPNAME))
}

GuiOnStart() {
    global CFG, APPNAME

    if (TYPING)
        return

    ReadControls()
    SaveSettings()
    RegisterHotkeys(CFG.hkStart, CFG.hkStop)

    Gui, Hide
    Sleep, 300

    t := Clipboard
    if (t = "") {
        Gui, Show, , %APPNAME% %APPVERSION%
        SetStatus("剪贴板是空的，先把要输入的文字复制进来。")
        return
    }

    hwnd := GetFocusHwnd()
    SetStatus("正在发送 " . StrLen(t) . " 字…")
    StartTyping(t, hwnd, false)
    SetStatus("已发送 " . StrLen(t) . " 字（每批 " . CFG.chunk . " 字）。")
    doneMsg := "已发送 " . StrLen(t) . " 字"
    TrayTip, %APPNAME%, %doneMsg%, 3
}

GuiOnSave() {
    global CFG

    ReadControls()
    SaveSettings()
    RegisterHotkeys(CFG.hkStart, CFG.hkStop)
    msg := "已保存：每批 " . CFG.chunk . " 字，块间隔 " . CFG.chunkDelay . "ms，字符间隔 " . CFG.charDelay . "ms，热键 " . CFG.hkStart
    SetStatus(msg)
}

;=====================================================================
;  热键
;=====================================================================
OnHotkeyStart() {
    global TYPING, CFG

    if (TYPING)
        return

    t := Clipboard
    if (t = "") {
        LogLine("剪贴板为空，忽略")
        return
    }

    hwnd := GetFocusHwnd()
    if (IsOwnWindow(hwnd)) {
        Gui, Hide
        Sleep, 250
        hwnd := GetFocusHwnd()
    }
    LogLine("热键触发，目标 0x" . Format("{:X}", hwnd) . "，长度 " . StrLen(t))

    if (!IsEditLike(hwnd) && CFG.engine = "auto")
        LogLine("[提示] 目标不是标准编辑框，无法回读校验，走键盘直投；想试消息注入用 --engine=imechar")

    StartTyping(t, hwnd, true)
}

OnHotkeyStop() {
    global ABORT
    ABORT := true
}

;=====================================================================
;  小工具
;=====================================================================
Pause(ms) {
    if (ms <= 0)
        return
    Sleep, %ms%
}

LogLine(s) {
    global CFG, LOGFILE

    FormatTime, ts, , HH:mm:ss
    line := ts . "  " . s
    FileAppend, %line%`n, %LOGFILE%
    if (CFG.out != "") {
        oFile := CFG.out
        FileAppend, %line%`n, %oFile%
    }
}

ShowTip(s) {
    if (s = "") {
        ToolTip
        return
    }
    tx := A_ScreenWidth - 520
    ToolTip, %s%, %tx%, 40
}

ToInt(v, def) {
    v := Trim(v)
    if v is integer
        return v + 0
    return def
}

ToHex(v) {
    v := Trim(v)
    if (SubStr(v, 1, 2) = "0x" || SubStr(v, 1, 2) = "0X")
        v := SubStr(v, 3)
    if v is xdigit
        return ("0x" . v) + 0
    return 0
}

;=====================================================================
;  界面事件
;=====================================================================
OnStartBtn:
    GuiOnStart()
return

OnStopBtn:
    ABORT := true
    SetStatus("已请求中止。")
return

OnSaveBtn:
    GuiOnSave()
return

OnCloseBtn:
    Gui, Hide
return

ShowPanel:
    RefreshClip()
    Gui, Show, , %APPNAME% %APPVERSION%
return

TrayExit:
    SaveSettings()
    ExitApp
return
