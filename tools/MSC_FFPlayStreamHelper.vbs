' TachyCapture - starts 'ffplaystream' hidden through the shared host script (mscl_tool.lua).
' Paths come from this file's own location, so it works from any working directory.
Set fso = CreateObject("Scripting.FileSystemObject")
Set objShell = CreateObject("WScript.Shell")
objShell.CurrentDirectory = fso.GetParentFolderName(WScript.ScriptFullName)
rootDir = fso.GetParentFolderName(fso.GetParentFolderName(WScript.ScriptFullName))
objShell.Run """" & rootDir & "\mpv.exe"" --script=""" & rootDir & "\data\script\mscl_tool.lua"" --script-opts=skip=1,tool=ffplaystream", 0, False
