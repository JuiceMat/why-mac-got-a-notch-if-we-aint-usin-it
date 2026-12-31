import AppKit

/// Volume propre à Musique et Spotify : équivalent direct de « sound volume » en AppleScript, sans lancer de programme.
/// Les appels attendent la réponse de l'app : jamais sur le thread principal.
enum PlayerVolume {
    static func read(_ player: Player) -> Float? {
        send("getd", to: player)?.paramDescriptor(forKeyword: code("----")).map { Float($0.int32Value) / 100 }
    }

    static func write(_ level: Float, to player: Player) {
        _ = send("setd", to: player, value: NSAppleEventDescriptor(int32: Int32((level * 100).rounded())))
    }

    private static func send(_ name: String, to player: Player, value: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor? {
        guard player.isRunning else { return nil }
        let property = NSAppleEventDescriptor.record()
        property.setDescriptor(NSAppleEventDescriptor(typeCode: code("prop")), forKeyword: code("want"))
        property.setDescriptor(NSAppleEventDescriptor(enumCode: code("prop")), forKeyword: code("form"))
        property.setDescriptor(NSAppleEventDescriptor(typeCode: code("pVol")), forKeyword: code("seld"))
        property.setDescriptor(.null(), forKeyword: code("from"))
        guard let object = property.coerce(toDescriptorType: code("obj ")) else { return nil }
        let event = NSAppleEventDescriptor(eventClass: code("core"), eventID: code(name),
                                           targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: player.rawValue),
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(object, forKeyword: code("----"))
        if let value { event.setParam(value, forKeyword: code("data")) }
        do {
            let reply = try event.sendEvent(options: .waitForReply, timeout: 5)
            if let error = reply.paramDescriptor(forKeyword: code("errn")), error.int32Value != 0 {
                Log.sound.error("Volume de \(player.name, privacy: .public) : erreur \(error.int32Value)")
                return nil
            }
            return reply
        } catch {
            Log.sound.error("Volume de \(player.name, privacy: .public) : \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func code(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}
