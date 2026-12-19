import Foundation

struct SystemMergeResult {
    let systems: [SAPSystem]
    let addedCount: Int
    let updatedCount: Int
    let missingCount: Int
    let preservedCount: Int
}

enum SystemMerge {
    static func merge(existing: [SAPSystem], imported: [SAPSystem]) -> SystemMergeResult {
        var importedByID: [String: SAPSystem] = [:]
        for item in imported {
            importedByID[item.id] = item
        }
        var result: [SAPSystem] = []
        var seen = Set<String>()
        var added = 0
        var updated = 0
        var missing = 0
        var preserved = 0

        for old in existing {
            if let incoming = importedByID[old.id] {
                var merged = old
                let connectionChanged = merged.host != incoming.host
                    || merged.port != incoming.port
                    || merged.sid != incoming.sid
                merged.host = incoming.host
                merged.port = incoming.port
                merged.sid = incoming.sid
                if merged.systemName.isEmpty || merged.systemName == old.sid {
                    merged.systemName = incoming.systemName
                }
                if merged.origin == nil || merged.origin == .unknown {
                    merged.origin = .sapGUI
                }
                merged.missingFromLandscape = nil
                if connectionChanged { updated += 1 } else { preserved += 1 }
                result.append(merged)
                seen.insert(old.id)
                continue
            }

            var kept = old
            if kept.origin == nil {
                kept.origin = kept.isLocalCopy == true ? .duplicate : .manual
            }
            if kept.origin == .sapGUI {
                kept.missingFromLandscape = true
                missing += 1
            } else {
                preserved += 1
            }
            result.append(kept)
            seen.insert(old.id)
        }

        for incoming in imported where seen.insert(incoming.id).inserted {
            var addedSystem = incoming
            addedSystem.origin = .sapGUI
            addedSystem.missingFromLandscape = nil
            result.append(addedSystem)
            added += 1
        }

        return SystemMergeResult(
            systems: result,
            addedCount: added,
            updatedCount: updated,
            missingCount: missing,
            preservedCount: preserved
        )
    }
}
