/**
 * Represents a single speech recognition result emitted by the transcriber CLI.
 */
export interface TranscriptionResult {
  error?: false;
  /** The recognized text for this result chunk. */
  text: string;
  
  /** 
   * Detailed timing and confidence data for individual words/segments.
   * Each segment is an array of 5 numbers.
   */
  segments: TranscriptionSegment[];
  
  /** 
   * Indicates if this is the final, immutable result for this chunk of audio.
   * If false, this is a partial result that may be updated in subsequent events.
   */
  isFinal: boolean;
}

/**
 * Represents a single recognized word or phrase segment.
 * Structured as a tuple for compact JSON serialization.
 */
export type TranscriptionSegment = [
  /** 
   * `substringRange.location`
   * The starting character index of this word in the transcribed `text` string.
   */
  location: number,
  
  /** 
   * `substringRange.length`
   * The number of characters this word takes up in the `text` string.
   */
  length: number,
  
  /** 
   * `confidence`
   * The speech recognizer's confidence level for this segment (0.0 to 1.0).
   */
  confidence: number,
  
  /** 
   * `timestamp`
   * The exact time in seconds (relative to the start of the audio) when this segment started being spoken.
   */
  timestamp: number,
  
  /** 
   * `duration`
   * The length of time in seconds that it took to speak this specific segment.
   */
  duration: number
];

/**
 * Represents a structured error event, emitted on stdout like results.
 */
export interface TranscriptionError {
  error: true;
  /** e.g. "CLI", "SFSpeechRecognizer", "DispatchIO", "kAFAssistantErrorDomain" */
  domain: string;
  code: number;
  message: string;
  hint?: string;
  /** Present when the requested locale is unsupported. */
  supportedLocales?: string[];
}

/**
 * Discriminated Union of all possible JSON outputs from the CLI.
 */
export type TranscriberOutput = TranscriptionResult | TranscriptionError;

// --- Example consumer ---
//
// import { spawn } from 'child_process';
// import type { TranscriberOutput } from './types';
//
// const child = spawn('transcriber', ['-i', 'audio.mp3']);
//
// // stdout is pure JSONL — buffer across chunks so partial lines don't break parsing
// let buffer = '';
// child.stdout.on('data', (chunk: Buffer) => {
//   buffer += chunk.toString('utf8');
//   let newline: number;
//   while ((newline = buffer.indexOf('\n')) !== -1) {
//     const line = buffer.slice(0, newline).trim();
//     buffer = buffer.slice(newline + 1);
//     if (!line) continue;
//
//     const output: TranscriberOutput = JSON.parse(line);
//     if (output.error) {
//       console.error(`❌ ${output.domain} (${output.code}): ${output.message}`);
//       if (output.hint) console.error(`Hint: ${output.hint}`);
//       if (output.supportedLocales) console.error(`Supported: ${output.supportedLocales.join(', ')}`);
//     } else {
//       console.log(`📝 ${output.text}${output.isFinal ? ' (final)' : ''}`);
//     }
//   }
// });
//
// // stderr is diagnostics only — forward it, never JSON.parse it
// child.stderr.on('data', (chunk: Buffer) => process.stderr.write(chunk));
//
// child.on('close', (code) => {
//   if (code !== 0) console.error(`transcriber exited with code ${code}`);
// });