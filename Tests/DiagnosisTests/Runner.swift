import Foundation

private var failures = 0

func expect(_ ok: Bool, line: Int = #line) {
    guard !ok else { return }
    failures += 1
    print("    failed at DiagnoserTests.swift:\(line)")
}

@main enum Runner {
    static func main() {
        for (name, test) in DiagnoserTests.all {
            let before = failures
            test()
            print(failures == before ? "ok    \(name)" : "FAIL  \(name)")
        }
        print("\(DiagnoserTests.all.count) tests, \(failures) failed checks")
        exit(failures == 0 ? 0 : 1)
    }
}
