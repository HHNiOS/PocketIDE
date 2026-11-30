import Foundation
import JavaScriptCore

enum ProjectTemplate: String, CaseIterable, Identifiable {
    case python = "Python Script"
    case web = "HTML / CSS / JS"
    case javascript = "JavaScript (Local)"
    case cpp = "C++ Console"
    case swift = "Swift CLI"
    case theos = "Theos Tweak"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .python: return "main.py — Run via SSH"
        case .web: return "index.html + style.css + app.js — Live Preview"
        case .javascript: return "app.js — Run offline on iPhone"
        case .cpp: return "main.cpp — Compile & run via SSH"
        case .swift: return "main.swift — Run via SSH"
        case .theos: return "Tweak.xm + Makefile — Build .deb via SSH"
        }
    }

    var icon: String {
        switch self {
        case .python: return "terminal.fill"
        case .web: return "globe"
        case .javascript: return "curlybraces"
        case .cpp: return "cpu"
        case .swift: return "swift"
        case .theos: return "hammer.fill"
        }
    }

    var files: [(name: String, content: String)] {
        switch self {
        case .python:
            return [(
                "main.py",
                """
                def main():
                    print("Hello from PocketIDE!")

                if __name__ == "__main__":
                    main()
                """
            )]
        case .web:
            return [
                (
                    "index.html",
                    """
                    <!DOCTYPE html>
                    <html lang="en">
                    <head>
                      <meta charset="UTF-8" />
                      <meta name="viewport" content="width=device-width, initial-scale=1.0" />
                      <title>PocketIDE Web</title>
                      <link rel="stylesheet" href="style.css" />
                    </head>
                    <body>
                      <main class="card">
                        <h1>Hello PocketIDE</h1>
                        <p id="status">Tap the button to test JavaScript.</p>
                        <button onclick="greet()">Run JS</button>
                      </main>
                      <script src="app.js"></script>
                    </body>
                    </html>
                    """
                ),
                (
                    "style.css",
                    """
                    body {
                      margin: 0;
                      font-family: -apple-system, sans-serif;
                      background: #121218;
                      color: #f4f4f6;
                      display: grid;
                      place-items: center;
                      min-height: 100vh;
                    }
                    .card {
                      padding: 24px;
                      border-radius: 16px;
                      background: #1c1c26;
                      text-align: center;
                    }
                    button {
                      margin-top: 12px;
                      padding: 10px 18px;
                      border: 0;
                      border-radius: 10px;
                      background: #2563eb;
                      color: white;
                      font-size: 15px;
                    }
                    """
                ),
                (
                    "app.js",
                    """
                    function greet() {
                      const el = document.getElementById('status');
                      el.textContent = 'Live Preview works at ' + new Date().toLocaleTimeString();
                      console.log('Button tapped!');
                    }
                    """
                )
            ]
        case .javascript:
            return [(
                "app.js",
                """
                // Runs directly offline using iOS JavaScriptCore
                const nums = [1, 2, 3, 4, 5];
                const sum = nums.reduce((a, b) => a + b, 0);
                console.log("Sum =", sum);
                sum;
                """
            )]
        case .cpp:
            return [(
                "main.cpp",
                """
                #include <iostream>

                int main() {
                    std::cout << "Hello from C++20!" << std::endl;
                    return 0;
                }
                """
            )]
        case .swift:
            return [(
                "main.swift",
                """
                import Foundation

                print("Hello from Swift!")
                """
            )]
        case .theos:
            return [
                (
                    "Tweak.xm",
                    """
                    #import <UIKit/UIKit.h>

                    %hook SpringBoard
                    - (void)applicationDidFinishLaunching:(id)application {
                        %orig;
                        NSLog(@"[MyTweak] Loaded!");
                    }
                    %end
                    """
                ),
                (
                    "Makefile",
                    """
                    TARGET := iphone:clang:latest:15.0
                    INSTALL_TARGET_PROCESSES = SpringBoard

                    include $(THEOS)/makefiles/common.mk

                    TWEAK_NAME = MyTweak
                    MyTweak_FILES = Tweak.xm
                    MyTweak_CFLAGS = -fobjc-arc

                    include $(THEOS_MAKE_PATH)/tweak.mk
                    """
                )
            ]
        }
    }
}

enum LocalJSRunner {
    static func run(code: String) -> [String] {
        var logs: [String] = []
        guard let ctx = JSContext() else {
            return ["[JS Error] Could not initialize JSContext"]
        }

        ctx.exceptionHandler = { _, exception in
            logs.append("[JS Error] \(exception?.toString() ?? "Unknown error")")
        }

        let logBlock: @convention(block) (JSValue) -> Void = { value in
            logs.append(value.toString())
        }
        ctx.evaluateScript("var console = {};")
        ctx.objectForKeyedSubscript("console")?.setObject(logBlock, forKeyedSubscript: "log" as NSString)

        if let result = ctx.evaluateScript(code), !result.isUndefined {
            logs.append("=> \(result.toString() ?? "nil")")
        }
        return logs.isEmpty ? ["[Done] (no output)"] : logs
    }
}
