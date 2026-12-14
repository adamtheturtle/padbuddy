//
//  check-appcast.swift
//  PadBuddy
//

import CryptoKit
import Foundation

do {
    let arguments = CommandLine.arguments
    guard arguments.count == 5 else {
        throw CocoaError(.fileReadInvalidFileName)
    }

    let archive = URL(fileURLWithPath: arguments[1])
    let expectedURL = arguments[2]
    let info = try Data(contentsOf: URL(fileURLWithPath: arguments[3]))
    let feedURL = URL(fileURLWithPath: arguments[4])
    let feed = try XMLDocument(contentsOf: feedURL, options: [.nodeLoadExternalEntitiesNever])
    let entries = try feed.nodes(forXPath: "/rss/channel/item/enclosure")
    let data = try Data(contentsOf: archive, options: .mappedIfSafe)
    guard entries.count == 1, let entry = entries.first as? XMLElement,
          entry.attribute(forName: "url")?.stringValue == expectedURL,
          entry.attribute(forName: "length")?.stringValue == String(data.count),
          let encoded = entry.attribute(forLocalName: "edSignature",
                                        uri: "http://www.andymatuschak.org/xml-namespaces/sparkle")?.stringValue,
          let signature = Data(base64Encoded: encoded),
          let metadata = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
          let key = metadata["SUPublicEDKey"] as? String,
          let publicKey = Data(base64Encoded: key),
          try Curve25519.Signing.PublicKey(rawRepresentation: publicKey).isValidSignature(signature, for: data)
    else {
        throw CocoaError(.fileReadCorruptFile)
    }
} catch {
    FileHandle.standardError.write(Data("Invalid Sparkle enclosure or app key: \(error)\n".utf8))
    exit(1)
}
