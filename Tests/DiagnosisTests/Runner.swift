import Foundation

private var failures = 0

func expect(_ ok: Bool, file: String = #fileID, line: Int = #line) {
    guard !ok else { return }
    failures += 1
    print("    failed at \(file):\(line)")
}

@main enum Runner {
    static func main() {
        let all =
            DiagnoserTests.all + BunnyTests.all + PileTests.all + WatchTests.all + AnswerTests.all
            + LeavingTests.all
        for (name, test) in all {
            let before = failures
            test()
            print(failures == before ? "ok    \(name)" : "FAIL  \(name)")
        }
        print("\(all.count) tests, \(failures) failed checks")
        exit(failures == 0 ? 0 : 1)
    }
}
