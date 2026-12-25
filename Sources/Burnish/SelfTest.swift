import AppKit
import AppTestKit

/// Self-test for agents: drives the app model, prints PASS or FAIL per check, and quits with 0 or 1.
/// tools/selftest.sh runs it on a store in /tmp. Add a check for every story with logic.
extension SelfTest {
    static func runIfRequested(model: AppModel) {
        run(allowed: Store.isOverridden) {
            model.log.post(.info, "Self-test", source: "App")
            await check("the log takes a line", within: .seconds(2), { model.log.entries.contains { $0.message == "Self-test" } })
            finish()
        }
    }
}
