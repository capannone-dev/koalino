/**
 * Specifies one recording in the content script: what it sends to Koalino and when.
 */
import { beforeEach, describe, expect, it } from "vitest";
import { MeetingRecorder, RecorderPorts, ownerParticipantId } from "../src/content/recorder";
import { HostMessage } from "../src/lib/messages";
import { slideSignatureOf } from "../src/lib/slides";

/** A recorder with a controllable clock and the messages it sent. */
function recorderFixture() {
  const sent: HostMessage[] = [];
  let clock = 1_000_000;
  const ports: RecorderPorts = {
    send: (message) => sent.push(message),
    now: () => clock,
    root: document,
  };
  const recorder = new MeetingRecorder({ meetingId: "browser-teams-1", title: "Weekly sync", ownerName: "Ada" }, ports);
  return {
    sent,
    recorder,
    advance: (ms: number) => {
      clock += ms;
    },
  };
}

/**
 * A share frame's signature as the page hook computes it (`slideSignatureOf`): a slide of one
 * grey `level` with a title and `lines` text lines.
 */
function slideSignature(level: number, lines = 0): number[] {
  const width = 320;
  const height = 180;
  const data = new Uint8ClampedArray(width * height * 4).fill(level);
  const ink = level > 128 ? 20 : 235;
  const bar = (top: number, right: number, barHeight: number) => {
    for (let y = top; y < top + barHeight; y += 1) {
      for (let x = 20; x < right; x += 1) data.set([ink, ink, ink, 255], (y * width + x) * 4);
    }
  };
  bar(12, 150, 10);
  for (let line = 0; line < lines; line += 1) bar(60 + line * 24, 200, 8);
  return Array.from(slideSignatureOf({ width, height, data }, null));
}

/** One second of audio at `level`. */
const second = (level: number) => new Int16Array(16_000).fill(level);

beforeEach(() => {
  document.body.innerHTML = "";
});

describe("ownerParticipantId", () => {
  it("is the same for one owner however the name is spaced or cased", () => {
    expect(ownerParticipantId(" Ada  Lovelace ")).toBe(ownerParticipantId("ada lovelace"));
  });

  // The app keeps the first name it saw for a participant ID, so a fixed ID kept a wrong name
  // ("Your profile") from an earlier version for good, and two owners of one browser would merge.
  it("differs between owners", () => {
    expect(ownerParticipantId("Ada Lovelace")).not.toBe(ownerParticipantId("Grace Hopper"));
  });

  it("is the plain owner ID when the name is unknown", () => {
    expect(ownerParticipantId("Me")).toBe("browser-owner");
  });
});

describe("MeetingRecorder", () => {
  it("announces the meeting with the owner", () => {
    const { sent } = recorderFixture();
    expect(sent[0]).toEqual({
      type: "meeting",
      meetingId: "browser-teams-1",
      title: "Weekly sync",
      startTimeMs: 1_000_000,
      participants: [{ id: ownerParticipantId("Ada"), name: "Ada" }],
    });
  });

  it("sends ten-second chunks of each track, skipping silence", () => {
    const { sent, recorder, advance } = recorderFixture();
    for (let index = 0; index < 20; index += 1) {
      advance(1_000);
      recorder.addAudio("remote", second(500));
      recorder.addAudio("microphone", second(0));
    }
    const audio = sent.filter((message) => message.type === "audio");
    expect(audio).toHaveLength(2);
    expect(audio.every((message) => message.type === "audio" && message.track === "remote")).toBe(true);
    expect(audio.map((message) => (message.type === "audio" ? message.timestampMs : -1))).toEqual([0, 10_000]);
  });

  it("names the owner on microphone chunks", () => {
    const { sent, recorder, advance } = recorderFixture();
    for (let index = 0; index < 10; index += 1) {
      advance(1_000);
      recorder.addAudio("microphone", second(400));
    }
    const [chunk] = sent.filter((message) => message.type === "audio");
    expect(chunk?.type === "audio" && chunk.participant?.id).toBe(ownerParticipantId("Ada"));
  });

  it("restarts a track's timing after a gap", () => {
    const { sent, recorder, advance } = recorderFixture();
    advance(1_000);
    recorder.addAudio("remote", second(500));
    advance(30_000);
    for (let index = 0; index < 10; index += 1) {
      recorder.addAudio("remote", second(500));
      advance(1_000);
    }
    const stamps = sent.flatMap((message) => (message.type === "audio" ? [message.timestampMs] : []));
    expect(stamps).toEqual([0, 30_000]);
  });

  it("ends with the captions, the live transcript and the meeting end", () => {
    const { sent, recorder, advance } = recorderFixture();
    document.body.innerHTML = `
      <div data-tid="call-transcript-indicator"></div>
      <div><div><span>Alan</span></div><span data-tid="closed-caption-text">Hello there.</span></div>
      <div data-tid="transcript-chat-message-g/1"><span data-tid="transcript-item-author">Alan</span>
        <div data-tid="call-transcript-panel-message">Hello there.</div></div>`;
    advance(2_000);
    recorder.observePage({ captions: true });
    recorder.stop();
    recorder.stop();

    expect(recorder.sawTeamsTranscript()).toBe(true);
    const tail = sent.slice(1).map((message) => (message.type === "document" ? message.kind : message.type));
    expect(tail).toEqual(["teams_captions", "teams_live_transcript", "ended"]);
    const captions = sent[1];
    expect(captions?.type === "document" && captions.text).toContain("00:00:02.000 --> 00:00:02.000\n<v Alan>Hello there.</v>");
  });

  it("elsewhere than Teams, reads no Teams transcript panel (#174)", () => {
    const { sent, recorder, advance } = recorderFixture();
    document.body.innerHTML = `
      <div data-tid="call-transcript-indicator"></div>
      <div data-tid="transcript-chat-message-g/1"><span data-tid="transcript-item-author">Alan</span>
        <div data-tid="call-transcript-panel-message">Hello there.</div></div>`;
    advance(2_000);
    recorder.observePage({ captions: false, teams: false });
    recorder.stop();

    expect(recorder.sawTeamsTranscript()).toBe(false);
    expect(sent.slice(1).map((message) => message.type)).toEqual(["ended"]);
  });

  it("on a page leaving mid-call, keeps what it has but does not end the meeting (#102)", () => {
    const { sent, recorder } = recorderFixture();
    document.body.innerHTML = `<div><div><span>Alan</span></div><span data-tid="closed-caption-text">Hello there.</span></div>`;
    recorder.observePage({ captions: true });
    recorder.addAudio("remote", second(500));
    recorder.interrupt();
    recorder.interrupt();
    recorder.stop();

    const tail = sent.slice(1).map((message) => (message.type === "document" ? message.kind : message.type));
    expect(tail).toEqual(["audio", "teams_captions"]);
  });

  it("a resumed recording keeps the first start, so its times follow on (#102)", () => {
    const sent: HostMessage[] = [];
    let clock = 1_000_000 + 90_000;
    const ports: RecorderPorts = { send: (message) => sent.push(message), now: () => clock, root: document };
    const recorder = new MeetingRecorder(
      { meetingId: "browser-teams-1", title: "Weekly sync", ownerName: "Ada", startMs: 1_000_000 },
      ports,
    );
    for (let index = 0; index < 10; index += 1) {
      clock += 1_000;
      recorder.addAudio("remote", second(500));
    }
    recorder.stop();

    expect(sent[0]).toMatchObject({ type: "meeting", meetingId: "browser-teams-1", startTimeMs: 1_000_000 });
    const audio = sent.find((message) => message.type === "audio");
    expect(audio?.type === "audio" && audio.timestampMs).toBe(90_000);
  });

  it("holds a settled slide's picture and sends it, stamped when it first settled, when the next slide comes (#222)", () => {
    const { sent, recorder, advance } = recorderFixture();
    const first = slideSignature(200);
    const second = slideSignature(40);
    expect(recorder.offerShareSignature(first)).toBe(false);
    advance(1_000);
    expect(recorder.offerShareSignature(first)).toBe(true);
    recorder.sendSlide("/9j/AA==");
    expect(recorder.offerShareSignature(first)).toBe(false);
    expect(sent.filter((message) => message.type === "slide")).toHaveLength(0);
    expect(recorder.counts().slides).toBe(1);

    advance(5_000);
    recorder.offerShareSignature(second);
    advance(1_000);
    expect(recorder.offerShareSignature(second)).toBe(true);
    expect(sent.filter((message) => message.type === "slide")).toEqual([
      { type: "slide", timestampMs: 1_000, image: "/9j/AA==" },
    ]);
    recorder.sendSlide("/9j/BB==");
    expect(recorder.counts().slides).toBe(2);
  });

  it("sends the latest picture of a slide that grew, with the time it first appeared (#222)", () => {
    const { sent, recorder, advance } = recorderFixture();
    const twoLines = slideSignature(255, 2);
    const threeLines = slideSignature(255, 3);
    recorder.offerShareSignature(twoLines);
    advance(1_000);
    expect(recorder.offerShareSignature(twoLines)).toBe(true);
    recorder.sendSlide("/9j/AA==");
    advance(4_000);
    recorder.offerShareSignature(threeLines);
    advance(1_000);
    expect(recorder.offerShareSignature(threeLines)).toBe(true);
    recorder.sendSlide("/9j/BB==");
    recorder.stop();
    expect(sent.filter((message) => message.type === "slide")).toEqual([
      { type: "slide", timestampMs: 1_000, image: "/9j/BB==" },
    ]);
    expect(recorder.counts().slides).toBe(1);
  });

  it("sends the held slide when the share ends, and when the page goes away (#222)", () => {
    const { sent, recorder, advance } = recorderFixture();
    const first = slideSignature(200);
    recorder.offerShareSignature(first);
    advance(1_000);
    recorder.offerShareSignature(first);
    recorder.sendSlide("/9j/AA==");
    recorder.resetSlides();
    expect(sent.filter((message) => message.type === "slide")).toHaveLength(1);

    recorder.offerShareSignature(first);
    advance(1_000);
    recorder.offerShareSignature(first);
    recorder.sendSlide("/9j/BB==");
    recorder.interrupt();
    expect(sent.filter((message) => message.type === "slide")).toEqual([
      { type: "slide", timestampMs: 1_000, image: "/9j/AA==" },
      { type: "slide", timestampMs: 2_000, image: "/9j/BB==" },
    ]);
  });

  it("keeps the earlier picture when encoding the newer one failed", () => {
    const { sent, recorder, advance } = recorderFixture();
    const first = slideSignature(200);
    recorder.offerShareSignature(first);
    advance(1_000);
    recorder.offerShareSignature(first);
    recorder.sendSlide("/9j/AA==");
    recorder.offerShareSignature(slideSignature(200, 3));
    advance(1_000);
    recorder.offerShareSignature(slideSignature(200, 3));
    recorder.sendSlide("");
    recorder.stop();
    expect(sent.filter((message) => message.type === "slide")).toEqual([
      { type: "slide", timestampMs: 1_000, image: "/9j/AA==" },
    ]);
  });

  it("sends no slide that was not asked for", () => {
    const { sent, recorder } = recorderFixture();
    recorder.sendSlide("/9j/AA==");
    expect(sent.filter((message) => message.type === "slide")).toHaveLength(0);
  });
});
