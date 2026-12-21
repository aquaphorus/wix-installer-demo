using System;
using WixToolset.Dtf.WindowsInstaller;

namespace DemoApp.CustomActions
{
    // The C# version of VBScriptAction.vbs. Called by CSharpAction.wxs.
    public static class CustomActions
    {
        // [CustomAction] makes the method callable from the MSI under its own name.
        [CustomAction]
        public static ActionResult SetCSharpMessage(Session session)
        {
            // Builds the message from the product name, version and current time.
            string message = "Hello from C#! " + session["ProductName"] + " " +
                             session["ProductVersion"] + " was set up on " + DateTime.Now;

            // CSHARPMESSAGE is written to the registry by CSharpAction.wxs.
            session["CSHARPMESSAGE"] = message;

            // Shows up in the msiexec log.
            session.Log("SetCSharpMessage: " + message);

            // Tells the installer the action succeeded.
            return ActionResult.Success;
        }
    }
}
