#Requires AutoHotkey v2.0
#SingleInstance Force

; Send the Windows Select All shortcut without triggering the line-start binding.
#a::Send "^a"
$^a::Send "{Home}"
$^e::Send "{End}"
; WSLg windows (ghostty etc.) are msrdc.exe: let Linux-side fcitx5 handle IME.
#HotIf !WinActive("ahk_exe msrdc.exe")
$^Space::Send "{vkF3sc029}"
#HotIf

LWin & Tab::AltTab
RWin & Tab::AltTab

~<#LCtrl Up::ToggleIme("LWin")
~<^LWin Up::ToggleIme("LControl")

ToggleIme(remainingModifier) {
    lastPressed := A_PriorKey
    if (lastPressed != "LControl" && lastPressed != "LWin")
        return

    if (remainingModifier = "LWin")
        Send "{Blind}{vkE8}"

    KeyWait remainingModifier
    if (A_PriorKey = lastPressed)
        Send WinActive("ahk_exe msrdc.exe") ? "^{Space}" : "{vkF3sc029}"
}
