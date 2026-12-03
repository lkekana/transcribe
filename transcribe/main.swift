import Foundation
import Speech
import AppKit
import AVFoundation

let app = NSApplication.shared

func enablePunctuationIfPossible(_ request: SFSpeechRecognitionRequest) {
    #if compiler(>=5.7.1)          // Xcode 14.1+: first toolchain with the macOS 13 SDK
    if #available(macOS 13.0, *) {
        request.addsPunctuation = true
    }
    #endif
}

class AppDelegate: NSObject, NSApplicationDelegate {
    private var recognitionRequest: SFSpeechRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        var locale = Locale(identifier: "en-US")
        var inputFilePath: String? = nil
	    var finalOnly = false
        
        var i = 1
        while i < args.count {
            let arg = args[i]
            if arg == "-i" || arg == "--input" {
                if i + 1 < args.count {
                    inputFilePath = args[i + 1]
                    i += 2
                    continue
                } else {
                    print("Error: Missing file path for \(arg)")
                    exit(1)
                }
            } else if arg == "-l" || arg == "--language" {
                if i + 1 < args.count {
                    locale = Locale(identifier: args[i + 1])
                    i += 2
                    continue
                } else {
                    print("Error: Missing locale for \(arg)")
                    exit(1)
                }
            } else if arg == "-f" || arg == "--final" {
                finalOnly = true
                i += 1
                continue
            } else if !arg.hasPrefix("-") {
                // Fallback for backward compatibility (e.g., `transcriber th`)
                locale = Locale(identifier: arg)
            }
            i += 1
        }

        let speechRecognizer = SFSpeechRecognizer(locale: locale)
        SFSpeechRecognizer.requestAuthorization({ (authStatus: SFSpeechRecognizerAuthorizationStatus) in
            if authStatus != .authorized {
                fatalError("Speech recognition authorization not granted.")
            }

            guard let guardedSpeechRecognizer = speechRecognizer else { fatalError("Unable to create a SpeechRecognizer object") }

            let onDeviceOnly = ProcessInfo.processInfo.environment["TRANSCRIBE_ON_DEVICE_ONLY"] == "1"

            // 2. Shared Callback for both File and Stdin approaches
            let taskCallback: (SFSpeechRecognitionResult?, Error?) -> Void = { result, error in
                var isFinal = false
                if let result = result {
                    isFinal = result.isFinal
                    var segmentsArray: [[Any]] = []
                    for segment in result.bestTranscription.segments {
                        let segmentDict: [Any] = [
                            segment.substringRange.location,
                            segment.substringRange.length,
                            segment.confidence,
                            segment.timestamp,
                            segment.duration,
                        ]
                        segmentsArray.append(segmentDict)
                    }
                    let notification: [String: Any] = [
                        "text": result.bestTranscription.formattedString,
                        "segments": segmentsArray,
                        "isFinal": result.isFinal,
                    ]
                    let jsonData = try! JSONSerialization.data(withJSONObject: notification)
                    if let jsonString = String(data: jsonData, encoding: String.Encoding.utf8) {
                        print(jsonString)
                        fflush(stdout)
                    }
                }
                if error != nil || isFinal {
                    self.recognitionRequest = nil
                    self.recognitionTask = nil
                    if let error = error {
                        fatalError(String(describing: error))
                    }
                    app.terminate(self)
                }
            }

            if let filePath = inputFilePath {
                // FILE MODE: Let Apple's framework decode the audio file
                let url = URL(fileURLWithPath: filePath)
                let request = SFSpeechURLRecognitionRequest(url: url)
                request.shouldReportPartialResults = !finalOnly
                if onDeviceOnly { request.requiresOnDeviceRecognition = true }

                // if #available(macOS 13.0, *) {
                //     request.addsPunctuation = true
                // }
                enablePunctuationIfPossible(request)
                
                self.recognitionRequest = request
                self.recognitionTask = guardedSpeechRecognizer.recognitionTask(with: request, resultHandler: taskCallback)
            } else {
                // STDIN MODE: Original behavior for raw PCM pipes
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.shouldReportPartialResults = !finalOnly
                if onDeviceOnly { request.requiresOnDeviceRecognition = true }

                // if #available(macOS 13.0, *) {
                //     request.addsPunctuation = true
                // }
                enablePunctuationIfPossible(request)
                
                self.recognitionRequest = request
                self.recognitionTask = guardedSpeechRecognizer.recognitionTask(with: request, resultHandler: taskCallback)
                self.readAudioFromStandardInput()
            }
        })
    }
    
    func readAudioFromStandardInput() {
        let stdinFileDescriptor = FileHandle.standardInput.fileDescriptor
        let ioChannel = DispatchIO(type: .stream, fileDescriptor: stdinFileDescriptor, queue: DispatchQueue.main) { (error) in
            if error != 0 {
                print("Error reading audio from standard input: \(error)")
            }
        }
        ioChannel.setLimit(lowWater: 1)
        ioChannel.setInterval(interval: .milliseconds(100))
        ioChannel.read(offset: 0, length: Int.max, queue: DispatchQueue.main) { (done, data, error) in
            if let data = data, !data.isEmpty {
                let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false)
                let audioBuffer = AVAudioPCMBuffer(pcmFormat: format!, frameCapacity: AVAudioFrameCount(data.count / 2))!
                audioBuffer.frameLength = audioBuffer.frameCapacity
                let audioBufferPointer = audioBuffer.int16ChannelData![0]
                data.withUnsafeBytes { bufferPointer in
                    audioBufferPointer.initialize(from: bufferPointer, count: data.count / 2)
                }
                
                // Safely cast back to the buffer subclass to append data
                if let bufferReq = self.recognitionRequest as? SFSpeechAudioBufferRecognitionRequest {
                    bufferReq.append(audioBuffer)
                }
            }
            
            if done {
                if let bufferReq = self.recognitionRequest as? SFSpeechAudioBufferRecognitionRequest {
                    bufferReq.endAudio()
                }
            }
        }
        ioChannel.resume()
    }
}

let delegate = AppDelegate()
app.delegate = delegate
app.run()
