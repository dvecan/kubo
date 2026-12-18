import Foundation

// Tolerant decoding: a field missing from an older data file takes its default value,
// so data saved by any earlier version still opens after an update.

extension KeyedDecodingContainer {
    fileprivate func value<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback()
    }
}

extension TodoTask {
    enum CodingKeys: String, CodingKey {
        case id, title, priority, day, timeMinutes, notes, audio, links, files, projectIDs, reminder, repeats, completedAt, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        id = c.value(.id, UUID())
        title = c.value(.title, "")
        priority = c.value(.priority, Priority.none)
        day = c.value(.day, nil as Date?)
        timeMinutes = c.value(.timeMinutes, nil as Int?)
        notes = c.value(.notes, "")
        audio = c.value(.audio, nil as AudioNote?)
        links = c.value(.links, [WebLink]())
        files = c.value(.files, [FileAttachment]())
        projectIDs = c.value(.projectIDs, [UUID]())
        reminder = c.value(.reminder, nil as Reminder?)
        repeats = c.value(.repeats, nil as Repeat?)
        completedAt = c.value(.completedAt, nil as Date?)
        createdAt = c.value(.createdAt, Date())
    }
}

extension Project {
    enum CodingKeys: String, CodingKey { case id, name, docked, colorIndex, icon }
    /// Projects used to belong to a work or personal space, whose icon they showed.
    private enum OldKeys: String, CodingKey { case space }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let oldIcon: String? = switch try decoder.container(keyedBy: OldKeys.self).value(.space, nil as String?) {
            case "work": "briefcase"
            case "personal": "person"
            default: nil
        }
        self.init(id: c.value(.id, UUID()), name: c.value(.name, String(localized: "Sin nombre")),
                  docked: c.value(.docked, false),
                  colorIndex: c.value(.colorIndex, nil as Int?), icon: c.value(.icon, oldIcon))
    }
}

extension WebLink {
    enum CodingKeys: String, CodingKey { case url, name }

    /// Links were saved as bare addresses before they could have a name.
    init(from decoder: Decoder) throws {
        if let url = try? decoder.singleValueContainer().decode(URL.self) {
            self.init(url)
        } else {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(try c.decode(URL.self, forKey: .url), name: c.value(.name, nil as String?))
        }
    }
}

extension AudioNote {
    enum CodingKeys: String, CodingKey { case fileName, duration, waveform, transcript }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(fileName: try c.decode(String.self, forKey: .fileName),
                  duration: c.value(.duration, 0), waveform: c.value(.waveform, [Float]()),
                  transcript: c.value(.transcript, nil as String?))
    }
}
