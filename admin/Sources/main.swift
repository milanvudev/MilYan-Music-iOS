import UIKit

// Entry point thủ công — @main/@UIApplicationMain không sinh _main dưới
// tổ hợp swiftc + -parse-as-library của build script này.
_ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil,
                      NSStringFromClass(AppDelegate.self))
