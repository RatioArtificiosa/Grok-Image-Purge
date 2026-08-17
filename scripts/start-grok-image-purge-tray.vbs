' Always go through the ensure launcher so a second host is not spawned.
Set sh = CreateObject("Wscript.Shell")
dir = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
sh.Run "wscript.exe //nologo """ & dir & "\ensure-grok-image-purge-tray.vbs""", 0, False
