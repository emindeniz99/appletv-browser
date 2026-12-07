// Probe: does App Transport Security let this app's own URLSession reach a named http host?
import Foundation
let url = URL(string: "http://example.com/")!
let done = DispatchSemaphore(value: 0)
URLSession(configuration: .ephemeral).dataTask(with: url) { data, response, error in
    if let error = error as NSError? {
        print("FAIL \(error.domain) \(error.code) \(error.localizedDescription)")
    } else {
        print("OK status \((response as? HTTPURLResponse)?.statusCode ?? -1), \(data?.count ?? 0) bytes")
    }
    done.signal()
}.resume()
_ = done.wait(timeout: .now() + 20)
