' Start the tray widget only if it is not already running.
Option Explicit
Dim sh, fso, dir, wmi, procs, proc, running, cmd
Set sh = CreateObject("Wscript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
running = False
Set wmi = GetObject("winmgmts:\\.\root\cimv2")
Set procs = wmi.ExecQuery("SELECT CommandLine FROM Win32_Process WHERE Name='powershell.exe' OR Name='pwsh.exe'")
For Each proc In procs
  If Not IsNull(proc.CommandLine) Then
    If InStr(1, proc.CommandLine, "grok-image-purge-tray.ps1", vbTextCompare) > 0 Then
      If InStr(1, proc.CommandLine, "-File", vbTextCompare) > 0 Then
        running = True
        Exit For
      End If
    End If
  End If
Next
If running Then
  WScript.Quit 0
End If
cmd = "powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & dir & "\grok-image-purge-tray.ps1"""
sh.Run cmd, 0, False
