import AppKit
import DeskArt
import DeskCore
import Carbon.HIToolbox
import SwiftUI

/// 介面字：中文、英文各一份，照設定檔的 language（不寫跟系統）
enum Lang {
    static var en: Bool { english(Config.shared) }
    static func english(_ c: Config) -> Bool {
        switch c.language?.lowercased() {
        case "en"?: return true
        case "zh"?: return false
        default: return !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
        }
    }
    /// 日期、時間照介面的語言寫：跟系統同一種就用系統的（12／24 小時照系統），不同才換
    static var locale: Locale {
        let sys = Locale.autoupdatingCurrent
        let zh = sys.language.languageCode?.identifier == "zh"
        return en == !zh ? sys : Locale(identifier: en ? "en_US" : "zh_Hant_TW")
    }
}

func L(_ zh: String, _ en: @autoclosure () -> String) -> String { Lang.en ? en() : zh }
