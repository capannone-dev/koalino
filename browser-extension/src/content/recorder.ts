/**
 * One recording of a Teams meeting in the content script (Issue #102): it announces the meeting
 * to Koalino, cuts the page hook's audio into chunks, follows captions and the transcript
 * panel, keeps screen-share slides, and at the end sends the captions and live transcript as
 * documents followed by the meeting end.
 *
 * All browser I/O is injected (`RecorderPorts`), so the class runs in tests. Times sent to the
 * core are milliseconds from the recording start. Nothing it handles is logged.
 */
import { CaptionCollector, TranscriptPanelCollector } from "../lib/captions";
import { HostMessage, HostParticipant, AudioTrack } from "../lib/messages";
import { PcmChunker, base64FromBytes, bytesFromSamples, isSilent, TARGET_SAMPLE_RATE } from "../lib/pcm";
import { SlideChangeDetector } from "../lib/slides";
import { readCaptions, readTranscriptPanel, isTeamsTranscriptRunning } from "../lib/teamsDom";

/** A gap this large between the audio received and the clock restarts a track's timing. */
const TIMING_GAP_MS = 3_000;
/** The owner's microphone track, as Teams participant, when the owner's name is unknown. */
const OWNER_PARTICIPANT_ID = "browser-owner";

/**
 * The participant ID of the owner's microphone track.
 *
 * The app maps a participant ID to a person once and keeps that person's name, so the ID carries
 * the owner's name: another owner of the same browser, or a name read correctly after a Teams
 * change, gets a person of their own instead of inheriting an earlier one.
 *
 * Inputs: The owner's name from the Teams page ("Me" when unknown).
 * Outputs: `browser-owner:<name>` in lower case with single spaces, or `browser-owner`.
 * Side effects: None.
 */
export function ownerParticipantId(ownerName: string): string {
  const normalized = ownerName.trim().replace(/\s+/g, " ").toLowerCase();
  return normalized === "" || normalized === "me" ? OWNER_PARTICIPANT_ID : `${OWNER_PARTICIPANT_ID}:${normalized}`;
}

/** What the recorder needs from the browser. */
export interface RecorderPorts {
  /** Sends a message to Koalino. */
  send(message: HostMessage): void;
  /** The current time (epoch ms). */
  now(): number;
  /** The page to read captions and the transcript panel from. */
  root: ParentNode;
}

/** The meeting being recorded. */
export interface RecorderMeeting {
  meetingId: string;
  title: string;
  ownerName: string;
  /**
   * When the meeting started (epoch ms), for a recording that continues one interrupted by a
   * reload (#102); its times then follow on from the first part. Absent: now.
   */
  startMs?: number;
}

/** One track's chunking state. */
interface TrackTiming {
  chunker: PcmChunker;
  /** Meeting time of the chunker's first sample. */
  startMs: number;
  /** Samples received so far. */
  samples: number;
}

/** Follows one meeting from start to end. */
export class MeetingRecorder {
  readonly startMs: number;
  private readonly captions = new CaptionCollector();
  private readonly transcriptPanel = new TranscriptPanelCollector();
  private readonly slides = new SlideChangeDetector();
  private readonly tracks = new Map<AudioTrack, TrackTiming>();
  private teamsTranscriptSeen = false;
  private stopped = false;
  private sentChunks = 0;
  private sentSlides = 0;
  /** When the slide on screen first settled, in meeting time; `null` before the first slide. */
  private shownSlideMs: number | null = null;
  /** Whether a picture of the slide on screen was asked for and `sendSlide` should take it. */
  private awaitingSlide = false;
  /**
   * The latest picture of the slide on screen, not sent yet (#222): it is sent once the next
   * slide comes, the share ends or the recording stops, so a slide that grew (a build, a paused
   * video) is sent once, complete.
   */
  private heldSlide: { timestampMs: number; image: string } | null = null;

  /** Starts the recording and announces the meeting. Side effects: Sends `meeting`. */
  constructor(
    private readonly meeting: RecorderMeeting,
    private readonly ports: RecorderPorts,
  ) {
    this.startMs = meeting.startMs ?? ports.now();
    ports.send({
      type: "meeting",
      meetingId: meeting.meetingId,
      title: meeting.title,
      startTimeMs: this.startMs,
      participants: [this.owner()],
    });
  }

  /** The owner as the microphone track's participant. */
  private owner(): HostParticipant {
    return { id: ownerParticipantId(this.meeting.ownerName), name: this.meeting.ownerName };
  }

  /** Milliseconds since the recording started. */
  private elapsedMs(): number {
    return Math.max(0, this.ports.now() - this.startMs);
  }

  /**
   * Takes about a second of 16 kHz audio from the page hook.
   *
   * Inputs: The track and its samples. Side effects: May send audio chunks (silent ones are
   * skipped); restarts the track's timing after a gap.
   */
  addAudio(track: AudioTrack, samples: Int16Array): void {
    if (this.stopped) return;
    const nowMs = this.elapsedMs();
    let timing = this.tracks.get(track);
    const receivedMs = timing ? timing.startMs + (timing.samples / TARGET_SAMPLE_RATE) * 1000 : 0;
    const arrivedStartMs = Math.max(0, nowMs - (samples.length / TARGET_SAMPLE_RATE) * 1000);
    if (timing && Math.abs(arrivedStartMs - receivedMs) > TIMING_GAP_MS) {
      timing.chunker.flush();
      timing = undefined;
    }
    if (!timing) {
      const startMs = Math.round(arrivedStartMs);
      timing = {
        startMs,
        samples: 0,
        chunker: new PcmChunker(startMs, (chunk) => {
          if (isSilent(chunk.samples)) return;
          this.sentChunks += 1;
          this.ports.send({
            type: "audio",
            track,
            ...(track === "microphone" ? { participant: this.owner() } : {}),
            timestampMs: chunk.timestampMs,
            pcm: base64FromBytes(bytesFromSamples(chunk.samples)),
          });
        }),
      };
      this.tracks.set(track, timing);
    }
    timing.samples += samples.length;
    timing.chunker.push(samples);
  }

  /**
   * Reads captions and the transcript panel (call about once a second).
   * Inputs: Whether to read captions, and whether the page is Teams (absent: it is).
   * Side effects: Updates the collectors.
   */
  observePage(options: { captions: boolean; teams?: boolean }): void {
    if (this.stopped) return;
    const nowMs = this.elapsedMs();
    if (options.captions) this.captions.observe(readCaptions(this.ports.root), nowMs);
    // Elsewhere than Teams (#174) the page has no Teams transcript panel to read.
    if (options.teams === false) return;
    if (isTeamsTranscriptRunning(this.ports.root)) this.teamsTranscriptSeen = true;
    this.transcriptPanel.observe(readTranscriptPanel(this.ports.root), nowMs);
  }

  /**
   * Offers the signature of a screen-share frame (`slideSignatureOf`, computed by the page hook; call
   * about once a second while a share is shown).
   *
   * Inputs: The signature (`slideSignatureOf`). Outputs: `true` when a new slide settled or the
   * shown one grew, so a picture of this frame should be handed to `sendSlide`. Side effects: On a
   * new slide, sends the previous slide's held picture and remembers when the new one settled.
   */
  offerShareSignature(signature: ArrayLike<number>): boolean {
    if (this.stopped) return false;
    const decision = this.slides.offer(Float32Array.from(signature));
    if (decision === null) return false;
    if (decision === "new") {
      this.sendHeldSlide();
      this.shownSlideMs = this.elapsedMs();
    }
    this.awaitingSlide = true;
    return true;
  }

  /**
   * Takes the picture asked for by `offerShareSignature` as the slide's latest; it is sent later
   * (see `heldSlide`), stamped with when the slide first settled.
   *
   * Inputs: The cropped slide as base64 JPEG ("" when it could not be read: the earlier picture
   * stays). Side effects: Holds it; a picture nobody asked for is dropped.
   */
  sendSlide(imageBase64: string): void {
    const timestampMs = this.shownSlideMs;
    const asked = this.awaitingSlide;
    this.awaitingSlide = false;
    if (this.stopped || !asked || timestampMs === null || imageBase64 === "") return;
    this.heldSlide = { timestampMs, image: imageBase64 };
  }

  /** The share ended or a new one started: sends the held slide and starts afresh. */
  resetSlides(): void {
    this.sendHeldSlide();
    this.slides.reset();
  }

  /** Sends the held slide picture, if any. Side effects: Sends a `slide` message. */
  private sendHeldSlide(): void {
    const held = this.heldSlide;
    this.heldSlide = null;
    if (!held || this.stopped) return;
    this.sentSlides += 1;
    this.ports.send({ type: "slide", timestampMs: held.timestampMs, image: held.image });
  }

  /** Whether Teams transcription was seen during the recording. */
  sawTeamsTranscript(): boolean {
    return this.teamsTranscriptSeen;
  }

  /** Counts for the popup. */
  counts(): { audioChunks: number; slides: number; captions: number } {
    const slides = this.sentSlides + (this.heldSlide ? 1 : 0);
    return { audioChunks: this.sentChunks, slides, captions: this.captions.cues().length };
  }

  /**
   * Ends the recording: flushes audio, sends the captions and live transcript, then the end.
   * Side effects: Sends messages; later calls do nothing.
   */
  stop(): void {
    if (this.stopped) return;
    this.sendCollected();
    this.ports.send({ type: "ended", meetingId: this.meeting.meetingId });
  }

  /**
   * Stops because the page is going away mid-call, perhaps to reload (#102): sends what was
   * collected but not the meeting's end, so a resumed recording continues the same meeting.
   * Side effects: Flushes audio; sends the captions and the live transcript collected so far.
   */
  interrupt(): void {
    if (this.stopped) return;
    this.sendCollected();
  }

  /** Flushes the audio, then sends the captions and the live transcript; stops the recorder. */
  private sendCollected(): void {
    for (const timing of this.tracks.values()) timing.chunker.flush();
    this.sendHeldSlide();
    this.stopped = true;
    if (!this.captions.isEmpty()) {
      this.ports.send({
        type: "document",
        kind: "teams_captions",
        mediaType: "text/vtt",
        text: this.captions.toVtt(),
        timestampMs: 0,
      });
    }
    if (!this.transcriptPanel.isEmpty()) {
      this.ports.send({
        type: "document",
        kind: "teams_live_transcript",
        mediaType: "text/vtt",
        text: this.transcriptPanel.toVtt(),
        timestampMs: 0,
      });
    }
  }
}
