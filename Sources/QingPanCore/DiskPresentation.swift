import Foundation

public extension DiskListInventory {
    static func scan() throws -> [DiskVolume] {
        // Read the startup volume once; avoid probing Recovery/Preboot/VM and
        // every internal device on each Disk Arbitration notification.
        let startup = try Command.plist("/usr/sbin/diskutil", ["info", "-plist", "/"])
        let list = try Command.plist("/usr/sbin/diskutil", ["list", "-plist", "external"])
        let ids = (list["AllDisks"] as? [String] ?? []).filter {
            $0.range(of: "\\Adisk[0-9]+(?:s[0-9]+){0,2}\\z", options: .regularExpression) != nil
        }
        let images = try? Command.plist("/usr/bin/hdiutil", ["info", "-plist"])
        let imageDevices = DiskListInventory.imageDevices(images: images?["images"] as? [[String: Any]] ?? [])
        let records = ids.compactMap { id -> [String: Any]? in
            guard var info = try? Command.plist("/usr/sbin/diskutil", ["info", "-plist", id]) else { return nil }
            // APFS exposes a synthesized container in addition to the actual
            // image device. Detach the image device and all its mounted volumes.
            if let target = imageDevices[id] { info["QingPanEjectDevice"] = target }
            return info
        }
        return DiskListInventory.normalize(records: records, startup: startup)
    }
}

public enum DiskEjection {
    public static func run(_ disk: DiskVolume) throws -> CommandResult {
        guard disk.canEject else { throw Failure("本机磁盘仅供查看，不能推出。") }
        if disk.isImage {
            let current = try DiskInventory.info(disk.id)
            let images = try Command.plist("/usr/bin/hdiutil", ["info", "-plist"])
            let devices = DiskListInventory.imageDevices(images: images["images"] as? [[String: Any]] ?? [])
            guard current.isImage, current.canEject, current.fingerprint == disk.fingerprint,
                  devices[disk.id] == disk.ejectDevice else {
                throw Failure("磁盘映像身份已变化，请刷新后重试。")
            }
            return try Command.run("/usr/bin/hdiutil", ["detach", "/dev/" + disk.ejectDevice])
        }
        return try Command.run("/usr/sbin/diskutil", ["eject", "/dev/" + disk.id])
    }
}
