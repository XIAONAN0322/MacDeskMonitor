import Foundation

// One login event for the current graphical session. No watchdog and no shell commands.
enum Login {
    static let label = "local.macwinstation.NodeMac.login"
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    static var arguments:[String] { ["/usr/bin/open", "-g", Bundle.main.bundlePath] }
    static var enabled:Bool {
        guard let bytes=try? Data(contentsOf:file),
              let job=try? PropertyListSerialization.propertyList(from:bytes,options:[],format:nil) as? [String:Any] else {return false}
        return job["Label"] as? String == label && job["ProgramArguments"] as? [String] == arguments
            && job["RunAtLoad"] as? Bool == true
    }
    static func set(_ on:Bool) throws {
        let fs=FileManager.default
        if on {
            if enabled { return }
            let job:[String:Any]=["ProgramArguments":arguments,"Label":label,"RunAtLoad":true,"LimitLoadToSessionType":"Aqua"]
            let bytes=try PropertyListSerialization.data(fromPropertyList:job,format:.xml,options:0)
            try fs.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try bytes.write(to:file,options:.withoutOverwriting)
            try fs.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
        } else if enabled {
            try fs.removeItem(at:file)
            // At login the one-shot job exits right after launch. Unload its cached definition if present.
            let job=Process()
            job.executableURL=URL(fileURLWithPath:"/bin/launchctl")
            job.arguments=["bootout","gui/\(getuid())/"+label]
            job.standardOutput=FileHandle.nullDevice
            job.standardError=FileHandle.nullDevice
            try? job.run()
        }
    }
}
