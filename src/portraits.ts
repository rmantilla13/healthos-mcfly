// Photos on the device (shared/portraits.ts). A reference for a portrait is shrunk to a JPEG here before it's uploaded.
// The profile photo is cut out here too (src/photo/process.ts), whether it's a photo or a portrait made from one: it's
// the picture in the menu and on the Family board, and the figure in the iPhone app.
import { MAX_REFERENCE_BASE64, MAX_REFERENCE_EDGE, type Portrait, type PortraitCreated, type PortraitReferenceInput } from '../shared/portraits.ts';
import { sendJson } from './lib.ts';
import type { ProcessedPhoto } from './photo/process.ts';

/** The image, served to its owner only. */
export const portraitImage = (p: Pick<Portrait, 'id'>) => `/api/portraits/${encodeURIComponent(p.id)}/image`;

/** An image file the browser can likely open (HEIC by its name, since some browsers give it no type). */
export const isImageFile = (file: File) => file.type.startsWith('image/') || /\.(heic|heif)$/i.test(file.name);

/**
 * The reference as a JPEG, longest side 1600 or less, drawn afresh on a canvas: that also leaves the file's metadata
 * (where and when it was taken, the camera) behind. Smaller again in the rare case it's still over the upload limit.
 */
export async function shrinkReference(file: File): Promise<{ input: PortraitReferenceInput; preview: string }> {
  const url = URL.createObjectURL(file);
  try {
    const img = new Image();
    img.src = url;
    await img.decode();
    for (let edge = MAX_REFERENCE_EDGE; edge >= 400; edge = Math.round(edge * 0.75)) {
      const scale = Math.min(1, edge / Math.max(img.naturalWidth, img.naturalHeight));
      const canvas = document.createElement('canvas');
      canvas.width = Math.round(img.naturalWidth * scale);
      canvas.height = Math.round(img.naturalHeight * scale);
      canvas.getContext('2d')!.drawImage(img, 0, 0, canvas.width, canvas.height);
      const preview = canvas.toDataURL('image/jpeg', 0.86);
      const image = preview.slice(preview.indexOf(',') + 1);
      if (image.length <= MAX_REFERENCE_BASE64) return { input: { image, width: canvas.width, height: canvas.height }, preview };
    }
    throw new Error('Too large');
  } finally {
    URL.revokeObjectURL(url);
  }
}

/** Saves a shrunk reference; the answer is the photo as stored, with its id. */
export const uploadReference = async (input: PortraitReferenceInput) => (await sendJson<PortraitCreated>('POST', '/portraits/reference', input)).portrait;

const base64 = (blob: Blob) =>
  new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).split(',')[1] ?? '');
    reader.onerror = () => reject(new Error("Couldn't read the new photo. Try again."));
    reader.readAsDataURL(blob);
  });

/** Not sendJson: the Mac takes the file itself, and the host may turn a big photo away without a word. */
async function postPhoto(path: string, type: string, body: BodyInit) {
  const res = await fetch(`/api/profile/photo${path}`, { method: 'POST', headers: { 'X-HealthOS': '1', 'Content-Type': type }, body }).catch(() => {
    throw new Error("Couldn't reach healthOS. Check your connection and try again.");
  });
  if (res.ok) return;
  const said = ((await res.json().catch(() => null)) as { error?: string } | null)?.error;
  throw new Error(said ?? (res.status === 413 ? 'That photo came out too large to save. Try another one.' : "Couldn't save the photo. Try again in a moment."));
}
/** The profile photo, in place of the one there was: a file for the Mac to cut out, or one already cut out here. */
export const savePhotoFile = (file: File) => postPhoto('', 'application/octet-stream', file);
export const saveCutout = async ({ cutout, avatar, meta }: ProcessedPhoto) =>
  postPhoto('/upload', 'application/json', JSON.stringify({ cutout: await base64(cutout), avatar: await base64(avatar), meta }));

/** Makes a ready portrait the profile photo: cut out on this device, saved and marked as the one in use. onStep gets each step's words. */
export async function makeProfilePhoto(p: Portrait, onStep: (step: string) => void) {
  onStep('Loading your portrait…');
  const res = await fetch(portraitImage(p)).catch(() => null);
  if (!res?.ok) throw new Error("Couldn't load this portrait. Check your connection and try again.");
  const blob = await res.blob();
  const { processPhoto } = await import('./photo/process.ts');
  const done = await processPhoto(new File([blob], 'portrait', { type: blob.type || p.mime }), onStep).catch((e: Error) => {
    throw /No face found/.test(e.message) ? new Error("healthOS couldn't find a face in this portrait, so it can't be your photo. Try making another.") : e;
  });
  onStep('Saving…');
  await saveCutout(done);
  // Marked only once it really is the profile photo.
  await sendJson('POST', `/portraits/${encodeURIComponent(p.id)}/choose`);
}
