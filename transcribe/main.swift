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

func emitErrorAndExit(domain: String, code: Int, message: String, hint: String? = nil) -> Never {
    var errorResponse: [String: Any] = [
        "error": true,
        "domain": domain,
        "code": code,
        "message": message
    ]
    if let hint = hint {
        errorResponse["hint"] = hint
    }

    if let jsonData = try? JSONSerialization.data(withJSONObject: errorResponse),
       let jsonString = String(data: jsonData, encoding: String.Encoding.utf8) {
        // Write to stderr so it doesn't pollute stdout for piping
        if let errData = (jsonString + "\n").data(using: .utf8) {
            FileHandle.standardError.write(errData)
        }
    }
    exit(1)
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
                    emitErrorAndExit(domain: "CLI", code: 400, message: "Missing file path for \(arg)", hint: "Usage: -i <path>")
                }
            } else if arg == "-l" || arg == "--language" {
                if i + 1 < args.count {
                    locale = Locale(identifier: args[i + 1])
                    i += 2
                    continue
                } else {
                    emitErrorAndExit(domain: "CLI", code: 400, message: "Missing locale for \(arg)", hint: "Usage: -l <locale>")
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
                emitErrorAndExit(
                    domain: "SFSpeechRecognizer",
                    code: 403,
                    message: "Speech recognition authorization not granted.",
                    hint: "Make sure Dictation is enabled in System Preferences > Keyboard > Dictation, or enable Siri."
                )
            }

            guard let guardedSpeechRecognizer = speechRecognizer else {
                emitErrorAndExit(
                    domain: "SFSpeechRecognizer",
                    code: 400,
                    message: "Unable to create a SpeechRecognizer object for locale '\(locale.identifier)'.",
                    hint: "The specified language code might be unsupported by Apple's Speech framework."
                )
            }

            let onDeviceOnly = ProcessInfo.processInfo.environment["TRANSCRIBE_ON_DEVICE_ONLY"] == "1"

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
                    if let jsonData = try? JSONSerialization.data(withJSONObject: notification),
                       let jsonString = String(data: jsonData, encoding: String.Encoding.utf8) {
                        print(jsonString)
                        fflush(stdout)
                    }
                }
                if error != nil || isFinal {
                    self.recognitionRequest = nil
                    self.recognitionTask = nil
                    if let error = error {
                        let nsError = error as NSError
                        emitErrorAndExit(
                            domain: nsError.domain,
                            code: nsError.code,
                            message: error.localizedDescription,
                            hint: "Ensure the file exists and is a CoreAudio-supported format (WAV, MP3, M4A, FLAC, AIFF). OGG and WMA are not supported."
                        )
                    } else {
                        // Success!
                        app.terminate(self)
                        exit(0)
                    }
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
                emitErrorAndExit(domain: "DispatchIO", code: Int(error), message: "Error reading audio from standard input")
            }
        }
        ioChannel.setLimit(lowWater: 1)
        ioChannel.setInterval(interval: .milliseconds(100))
        ioChannel.read(offset: 0, length: Int.max, queue: DispatchQueue.main) { (done, data, error) in
            if let data = data, !data.isEmpty {
                guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false) else { return }
                guard let audioBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(data.count / 2)) else { return }

                audioBuffer.frameLength = audioBuffer.frameCapacity

                guard let audioBufferPointer = audioBuffer.int16ChannelData?[0] else { return }
                data.withUnsafeBytes { bufferPointer in
                    audioBufferPointer.initialize(from: bufferPointer, count: data.count / 2)
                }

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
