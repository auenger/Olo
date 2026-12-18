import Foundation

enum HubBuild {
    #if OLO_DEVELOPMENT
    static let name = "Olo Hub Dev"
    static let port: UInt16 = 18767
    #else
    static let name = "Olo Hub"
    static let port: UInt16 = 18766
    #endif
}
