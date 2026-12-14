import Foundation

@main
struct CancellationTest {
    static func main() {
        let job = AnalysisJob()
        job.cancel()
        do {
            _ = try LoudnessAnalyzer.analyze(URL(fileURLWithPath: CommandLine.arguments[1]), job: job)
            fputs("Cancelled scan unexpectedly returned a result.\n", stderr)
            exit(1)
        } catch is AnalysisCancelled {
            print("Cancellation test passed: a cancelled job never returns partial measurements.")
        } catch {
            fputs("Unexpected error: \(error)\n", stderr)
            exit(1)
        }
    }
}
