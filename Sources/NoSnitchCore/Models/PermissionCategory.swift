import Foundation

public enum PermissionCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case camera
    case microphone
    case screenRecording
    case location
    case photos
    case contacts
    case calendar
    case reminders
    case fullDiskAccess
    case filesAndFolders
    case accessibility
    case inputMonitoring
    case automation
    case bluetooth
    case localNetwork
    case speechRecognition
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .camera: return "摄像头"
        case .microphone: return "麦克风"
        case .screenRecording: return "录屏与系统录音"
        case .location: return "定位服务"
        case .photos: return "相册"
        case .contacts: return "通讯录"
        case .calendar: return "日历"
        case .reminders: return "提醒事项"
        case .fullDiskAccess: return "完全磁盘访问"
        case .filesAndFolders: return "文件和文件夹"
        case .accessibility: return "辅助功能"
        case .inputMonitoring: return "输入监控"
        case .automation: return "自动化控制"
        case .bluetooth: return "蓝牙"
        case .localNetwork: return "本地网络"
        case .speechRecognition: return "语音识别"
        case .other: return "其他隐私权限"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .camera: return "video.fill"
        case .microphone: return "mic.fill"
        case .screenRecording: return "rectangle.dashed.badge.record"
        case .location: return "location.fill"
        case .photos: return "photo.on.rectangle"
        case .contacts: return "person.crop.circle"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .fullDiskAccess: return "internaldrive.fill"
        case .filesAndFolders: return "folder.fill"
        case .accessibility: return "accessibility"
        case .inputMonitoring: return "keyboard.fill"
        case .automation: return "gearshape.2.fill"
        case .bluetooth: return "antenna.radiowaves.left.and.right"
        case .localNetwork: return "network"
        case .speechRecognition: return "waveform"
        case .other: return "lock.shield.fill"
        }
    }

    public var isLiveSensor: Bool {
        switch self {
        case .camera, .microphone, .screenRecording, .location:
            return true
        default:
            return false
        }
    }

    public var isHighSensitivity: Bool {
        switch self {
        case .camera, .microphone, .screenRecording, .location, .fullDiskAccess, .accessibility, .inputMonitoring:
            return true
        default:
            return false
        }
    }

    /// Deep link directly to the corresponding macOS System Settings -> Privacy & Security pane.
    public var systemSettingsURL: URL {
        let anchor: String
        switch self {
        case .camera: anchor = "Privacy_Camera"
        case .microphone: anchor = "Privacy_Microphone"
        case .screenRecording: anchor = "Privacy_ScreenCapture"
        case .location: anchor = "Privacy_LocationServices"
        case .photos: anchor = "Privacy_Photos"
        case .contacts: anchor = "Privacy_Contacts"
        case .calendar: anchor = "Privacy_Calendars"
        case .reminders: anchor = "Privacy_Reminders"
        case .fullDiskAccess: anchor = "Privacy_AllFiles"
        case .filesAndFolders: anchor = "Privacy_FilesAndFolders"
        case .accessibility: anchor = "Privacy_Accessibility"
        case .inputMonitoring: anchor = "Privacy_ListenEvent"
        case .automation: anchor = "Privacy_Automation"
        case .bluetooth: anchor = "Privacy_Bluetooth"
        case .localNetwork: anchor = "Privacy_LocalNetwork"
        case .speechRecognition: anchor = "Privacy_SpeechRecognition"
        case .other: anchor = "Privacy"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    public static func fromTCCService(_ service: String) -> PermissionCategory {
        let normalized = service.trimmingCharacters(in: .whitespacesAndNewlines)
        switch normalized {
        case "kTCCServiceCamera":
            return .camera
        case "kTCCServiceMicrophone":
            return .microphone
        case "kTCCServiceScreenCapture", "kTCCServiceAudioCapture", "kTCCServiceScreenCaptureSystemAudio":
            return .screenRecording
        case "kTCCServiceLocation", "kTCCServiceSystemPolicyLocation":
            return .location
        case "kTCCServicePhotos", "kTCCServicePhotosAdd":
            return .photos
        case "kTCCServiceAddressBook", "kTCCServiceContactsLimited", "kTCCServiceContactsFull":
            return .contacts
        case "kTCCServiceCalendar":
            return .calendar
        case "kTCCServiceReminders":
            return .reminders
        case "kTCCServiceSystemPolicyAllFiles":
            return .fullDiskAccess
        case "kTCCServiceSystemPolicyDesktopFolder",
             "kTCCServiceSystemPolicyDocumentsFolder",
             "kTCCServiceSystemPolicyDownloadsFolder",
             "kTCCServiceSystemPolicyNetworkVolumes",
             "kTCCServiceSystemPolicyRemovableVolumes",
             "kTCCServiceSystemPolicySysAdminFiles",
             "kTCCServiceFileProviderDomain",
             "kTCCServiceFileProviderPresence":
            return .filesAndFolders
        case "kTCCServiceAccessibility":
            return .accessibility
        case "kTCCServiceListenEvent", "kTCCServicePostEvent":
            return .inputMonitoring
        case "kTCCServiceAppleEvents":
            return .automation
        case "kTCCServiceBluetoothAlways", "kTCCServiceBluetoothPeripheral", "kTCCServiceBluetoothWhileInUse":
            return .bluetooth
        case "kTCCServiceLocalNetwork":
            return .localNetwork
        case "kTCCServiceSpeechRecognition":
            return .speechRecognition
        default:
            if normalized.localizedCaseInsensitiveContains("Camera") { return .camera }
            if normalized.localizedCaseInsensitiveContains("Microphone") { return .microphone }
            if normalized.localizedCaseInsensitiveContains("ScreenCapture") { return .screenRecording }
            if normalized.localizedCaseInsensitiveContains("Location") { return .location }
            if normalized.localizedCaseInsensitiveContains("Photo") { return .photos }
            if normalized.localizedCaseInsensitiveContains("AddressBook") || normalized.localizedCaseInsensitiveContains("Contact") { return .contacts }
            if normalized.localizedCaseInsensitiveContains("Calendar") { return .calendar }
            if normalized.localizedCaseInsensitiveContains("Reminder") { return .reminders }
            if normalized.localizedCaseInsensitiveContains("AllFiles") { return .fullDiskAccess }
            if normalized.localizedCaseInsensitiveContains("Folder") || normalized.localizedCaseInsensitiveContains("Volume") { return .filesAndFolders }
            if normalized.localizedCaseInsensitiveContains("Accessibility") { return .accessibility }
            if normalized.localizedCaseInsensitiveContains("ListenEvent") || normalized.localizedCaseInsensitiveContains("PostEvent") { return .inputMonitoring }
            if normalized.localizedCaseInsensitiveContains("AppleEvents") { return .automation }
            if normalized.localizedCaseInsensitiveContains("Bluetooth") { return .bluetooth }
            if normalized.localizedCaseInsensitiveContains("LocalNetwork") { return .localNetwork }
            if normalized.localizedCaseInsensitiveContains("Speech") { return .speechRecognition }
            return .other
        }
    }
}
