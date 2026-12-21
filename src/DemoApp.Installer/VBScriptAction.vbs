' Simple script that updates the registry
' Runs inside windows installer, which provides the session object and is called by VBScriptAction.wxs
Function SetVBScriptMessage()
    ' Windows Installer constants (VBScript has no built-in names for them)
    Const msiMessageTypeInfo = &H04000000
    Const msiDoActionStatusSuccess = 1
' Records version info to the registry
    Dim message, record
    ' Builds the message from the product name, version and current time.
    message = "Hello from VBScript! " & Session.Property("ProductName") & " " & _
              Session.Property("ProductVersion") & " was set up on " & Now

    ' "VBSCRIPTMESSAGE" is called from VBScriptAction.wxs
    Session.Property("VBSCRIPTMESSAGE") = message

    ' Shows up in the msiexec log.
    Set record = Session.Installer.CreateRecord(1)
    record.StringData(0) = "SetVBScriptMessage: [1]"
    record.StringData(1) = message
    Session.Message msiMessageTypeInfo, record

    ' Tells the installer the action succeeded.
    SetVBScriptMessage = msiDoActionStatusSuccess
End Function
