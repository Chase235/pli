import AppKit
import Darwin
import PliUI

// Every pli socket and pipe already refuses SIGPIPE; this keeps any other writer from ending the app.
signal(SIGPIPE, SIG_IGN)
let application = NSApplication.shared
let controller: AppController
do {
    controller = try AppController.launching(arguments: CommandLine.arguments)
} catch {
    FileHandle.standardError.write(Data("pli: \(error)\n".utf8))
    exit(64)
}
application.delegate = controller
application.setActivationPolicy(controller.isSmokeRun ? .prohibited : .regular)
let updates = Updates(quit: { controller.quitForUpdate() })
if !controller.isSmokeRun { updates.start() }
if controller.isLive { Usage.start() }
MainMenu.updatesItem = { updates.menuItem() }
application.mainMenu = MainMenu.make(commands: controller.commands)
application.run()
