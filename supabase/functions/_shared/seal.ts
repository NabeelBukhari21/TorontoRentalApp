// ============================================================================
//  Purrperty — sealing a signed envelope
// ============================================================================
//  When every signer has signed, the original PDF gets two more parts:
//
//   1. A signatures page: each signer's drawn signature, typed name, role,
//      time (Toronto) and the IP they signed from.
//   2. A certificate of completion: the envelope, the SHA-256 of the
//      original document, and every event in order.
//
//  The original's SHA-256 is recomputed first; if the file in storage no
//  longer matches what was sent, nothing is sealed and the failure is
//  logged. The sealed file's own SHA-256 is stored on the envelope.
// ============================================================================

import { PDFDocument, type PDFFont, type PDFPage, rgb, StandardFonts } from "npm:pdf-lib@1.17.1";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";

export interface SealSigner {
  position: number;
  name: string;
  role: string;
  typed_name: string | null;
  signed_at: string | null;
  signed_ip: string | null;
  signed_user_agent: string | null;
  /** PNG bytes. */
  signature: Uint8Array | null;
}

export interface SealEvent {
  kind: string;
  at: string;
  actor_name: string | null;
  ip: string | null;
}

export interface SealInput {
  envelopeId: string;
  title: string;
  organization: string;
  documentSha256: string;
  signers: SealSigner[];
  events: SealEvent[];
}

export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  // Copied into a plain ArrayBuffer: the digest takes no shared buffers.
  const digest = await crypto.subtle.digest("SHA-256", new Uint8Array(bytes).buffer as ArrayBuffer);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Helvetica only covers Latin-1; anything else becomes "?" rather than failing. */
export function latin1(text: string): string {
  return text
    .replace(/[‘’]/g, "'")
    .replace(/[“”]/g, '"')
    .replace(/[–—]/g, "-")
    .replace(/[^\x20-\x7E\xA0-\xFF]/gu, "?");
}

const toronto = (iso: string | null) =>
  iso
    ? new Date(iso).toLocaleString("en-CA", { timeZone: "America/Toronto", dateStyle: "medium", timeStyle: "long" })
    : "-";

const ink = rgb(0.17, 0.09, 0.07);
const muted = rgb(0.46, 0.35, 0.32);

/** A page writer that starts a new page when it runs out of room. */
class Writer {
  page: PDFPage;
  y = 0;
  constructor(private doc: PDFDocument, private font: PDFFont, private bold: PDFFont) {
    this.page = this.newPage();
  }
  newPage(): PDFPage {
    this.page = this.doc.addPage([612, 792]);
    this.y = 792 - 56;
    return this.page;
  }
  ensure(height: number) {
    if (this.y - height < 56) this.newPage();
  }
  line(text: string, size = 10, opts: { bold?: boolean; color?: ReturnType<typeof rgb>; indent?: number } = {}) {
    const font = opts.bold ? this.bold : this.font;
    const width = 612 - 112 - (opts.indent ?? 0);
    // Simple word wrap.
    const words = latin1(text).split(/\s+/);
    let current = "";
    const lines: string[] = [];
    for (const word of words) {
      const next = current ? `${current} ${word}` : word;
      if (font.widthOfTextAtSize(next, size) > width && current) {
        lines.push(current);
        current = word;
      } else {
        current = next;
      }
    }
    if (current) lines.push(current);
    for (const l of lines) {
      this.ensure(size + 4);
      this.page.drawText(l, { x: 56 + (opts.indent ?? 0), y: this.y - size, size, font, color: opts.color ?? ink });
      this.y -= size + 4;
    }
  }
  gap(h: number) {
    this.y -= h;
  }
}

/** The sealed PDF: original pages, then signatures, then the certificate. */
export async function buildSealedPdf(original: Uint8Array, input: SealInput): Promise<Uint8Array> {
  const doc = await PDFDocument.load(original, { updateMetadata: false });
  const font = await doc.embedFont(StandardFonts.Helvetica);
  const bold = await doc.embedFont(StandardFonts.HelveticaBold);
  const w = new Writer(doc, font, bold);

  // ── Signatures ────────────────────────────────────────────────────────────
  w.line("Signatures", 20, { bold: true });
  w.line(input.title, 11, { color: muted });
  w.gap(16);
  for (const signer of [...input.signers].sort((a, b) => a.position - b.position)) {
    w.ensure(130);
    if (signer.signature) {
      try {
        const png = await doc.embedPng(signer.signature);
        const scale = Math.min(220 / png.width, 60 / png.height, 1);
        w.page.drawImage(png, { x: 56, y: w.y - 60, width: png.width * scale, height: png.height * scale });
      } catch {
        w.page.drawText("[signature image unreadable]", { x: 56, y: w.y - 30, size: 9, font, color: muted });
      }
    }
    w.y -= 66;
    w.page.drawLine({ start: { x: 56, y: w.y }, end: { x: 330, y: w.y }, thickness: 0.8, color: ink });
    w.gap(6);
    w.line(`${signer.typed_name ?? signer.name} (${signer.role})`, 11, { bold: true });
    w.line(`Signed ${toronto(signer.signed_at)} from ${signer.signed_ip ?? "unknown IP"}`, 9, { color: muted });
    w.gap(18);
  }

  // ── Certificate ───────────────────────────────────────────────────────────
  w.newPage();
  w.line("Certificate of completion", 20, { bold: true });
  w.gap(6);
  w.line(`Document: ${input.title}`, 11);
  w.line(`From: ${input.organization}`, 11);
  w.line(`Envelope: ${input.envelopeId}`, 9, { color: muted });
  w.line(`SHA-256 of the document as sent: ${input.documentSha256}`, 9, { color: muted });
  w.gap(10);
  w.line(
    "Each signer agreed to sign electronically, typed their name and drew their signature. " +
      "The document was fingerprinted when it was sent, and checked against that fingerprint before " +
      "this seal was added. Electronic signatures are recognised under Ontario's Electronic Commerce Act, 2000.",
    10,
  );
  w.gap(14);
  w.line("History", 13, { bold: true });
  w.gap(2);
  for (const event of input.events) {
    const who = event.actor_name ? ` - ${event.actor_name}` : "";
    const where = event.ip ? ` (${event.ip})` : "";
    w.line(`${toronto(event.at)}  ${event.kind}${who}${where}`, 9, { indent: 4 });
  }
  w.gap(12);
  w.line(`Sealed ${toronto(new Date().toISOString())} by Purrperty.`, 9, { color: muted });

  return await doc.save();
}

/** Seals one envelope, with the service client. Safe to call twice. */
export async function sealEnvelope(
  db: SupabaseClient,
  envelopeId: string,
): Promise<{ ok: boolean; status: string; message?: string }> {
  const { data: envelope } = await db.from("signature_envelopes").select("*").eq("id", envelopeId).single();
  if (!envelope) return { ok: false, status: "missing" };
  if (envelope.status === "completed") return { ok: true, status: "completed" };
  if (envelope.status !== "signed") return { ok: false, status: envelope.status, message: "Not everyone has signed." };

  const fail = async (message: string) => {
    await db.rpc("record_envelope_seal_failed", { p_envelope_id: envelopeId, p_detail: message });
    return { ok: false, status: "seal_failed", message };
  };

  const { data: file, error: downloadError } = await db.storage.from("signatures").download(envelope.document_path);
  if (downloadError || !file) return await fail("The original document couldn't be read.");
  const original = new Uint8Array(await file.arrayBuffer());
  if ((await sha256Hex(original)) !== envelope.document_sha256) {
    return await fail("The document changed after it was sent. Nothing was sealed.");
  }

  const { data: signers } = await db.from("signature_signers")
    .select("position, name, role, typed_name, signed_at, signed_ip, signed_user_agent, signature_png")
    .eq("envelope_id", envelopeId);
  const { data: events } = await db.from("signature_events")
    .select("kind, at, actor_name, ip").eq("envelope_id", envelopeId).order("at");
  const { data: org } = await db.from("organizations").select("name").eq("id", envelope.organization_id).single();

  const sealed = await buildSealedPdf(original, {
    envelopeId,
    title: envelope.title,
    organization: org?.name ?? "",
    documentSha256: envelope.document_sha256,
    signers: (signers ?? []).map((s) => ({ ...s, signature: decodeBytea(s.signature_png) })),
    events: events ?? [],
  });

  const path = `${envelope.organization_id}/${envelopeId}/sealed.pdf`;
  const { error: uploadError } = await db.storage.from("signatures")
    .upload(path, sealed, { contentType: "application/pdf", upsert: true });
  if (uploadError) return await fail("The sealed copy couldn't be saved.");

  await db.rpc("record_envelope_sealed", {
    p_envelope_id: envelopeId,
    p_sealed_path: path,
    p_sealed_sha256: await sha256Hex(sealed),
  });
  return { ok: true, status: "completed" };
}

/** PostgREST returns bytea as "\x…" hex. */
export function decodeBytea(value: unknown): Uint8Array | null {
  if (typeof value !== "string" || !value.startsWith("\\x")) return null;
  const hex = value.slice(2);
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}
