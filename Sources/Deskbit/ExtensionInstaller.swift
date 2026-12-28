import Foundation

enum ExtensionStatus { case missing, installed, conflict }

protocol ExtensionInstaller {
    var destination: URL { get }
    var status: ExtensionStatus { get }
    func install() throws
}
