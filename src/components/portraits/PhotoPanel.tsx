// Your photo, in Profile: the picture in the menu and on the Family board. On the Mac the server cuts it out with
// Apple's Vision; hosted, it's cut out right here and nothing is sent until you save it. The portrait studio opens from
// here too, for a picture made from your photo.
import { useEffect, useState } from 'react';
import type { PortraitList } from '../../../shared/portraits.ts';
import type { Status } from '../../../shared/types.ts';
import { notifyDataChanged, sendJson, useApi } from '../../lib.ts';
import type { ProcessedPhoto } from '../../photo/process.ts';
import { isImageFile, saveCutout, savePhotoFile } from '../../portraits.ts';
import { Confirm, DropZone, Panel, Problem, Row, useAction } from '../../ui/ui.tsx';
import { AvatarFace } from '../shell/Avatar.tsx';
import { PortraitStudio } from './PortraitStudio.tsx';

export function PhotoPanel({ status }: { status: Status }) {
  const { data } = useApi<PortraitList>('/portraits');
  const save = useAction();
  /** What it's doing, then what it did. */
  const [said, setSaid] = useState('');
  /** Hosted: cut out, and waiting to be saved. */
  const [cut, setCut] = useState<(ProcessedPhoto & { url: string }) | null>(null);
  const [open, setOpen] = useState<'portraits' | 'remove' | null>(null);
  useEffect(() => () => void (cut && URL.revokeObjectURL(cut.url)), [cut]);

  const choose = ([file]: File[]) =>
    save.run(async () => {
      if (!isImageFile(file)) throw new Error('Choose an image file (JPEG or PNG).');
      setSaid('Cutting out your photo…');
      if (status.hosted) {
        const { processPhoto } = await import('../../photo/process.ts');
        const done = await processPhoto(file, setSaid);
        setSaid('');
        return setCut({ ...done, url: URL.createObjectURL(done.avatar) });
      }
      await savePhotoFile(file);
      setSaid('Photo saved.');
      notifyDataChanged();
    });
  const keep = (photo: ProcessedPhoto) =>
    save.run(async () => {
      setSaid('Saving…');
      await saveCutout(photo);
      setCut(null);
      setSaid('Photo saved.');
      notifyDataChanged();
    });

  const made = data?.portraits.length ?? 0;
  return (
    <Panel title="Your photo">
      <div className="photo-now">
        <span className="avatar">{cut ? <img src={cut.url} alt="Your new photo" /> : <AvatarFace status={status} />}</span>
        <div>
          <p>{cut ? 'This is how it came out. Save it to use it.' : 'Your picture in the menu and on the Family board. It can be your figure in the iPhone app too.'}</p>
          {status.photo && !cut && (
            <button type="button" className="btn btn-plain btn-danger btn-small" disabled={save.busy} onClick={() => setOpen('remove')}>
              Remove photo
            </button>
          )}
        </div>
      </div>
      {cut ? (
        <div className="line">
          <button type="button" className="btn btn-primary" disabled={save.busy} onClick={() => keep(cut)}>
            Save photo
          </button>
          <button type="button" className="btn" disabled={save.busy} onClick={() => setCut(null)}>
            Cancel
          </button>
        </div>
      ) : (
        <DropZone
          button={status.photo ? 'Choose a new photo' : 'Choose a photo'}
          hint={status.hosted ? "It's cut out on this device. Only the cut-out, a small picture of your face and the points for your readings are saved." : "It's cut out on this Mac and saved here."}
          accept="image/*,.heic,.heif"
          disabled={save.busy}
          onFiles={choose}
        />
      )}
      <p className={said && !save.error ? 'small quiet' : 'sr-only'} role="status">
        {!save.error && said}
      </p>
      <Problem>{save.error}</Problem>
      <div className="rows">
        <Row icon="image" title="Your portrait photos" note={made ? `${made} ${made === 1 ? 'picture' : 'pictures'}` : 'Make a portrait from a photo of you'} onClick={() => setOpen('portraits')} />
      </div>
      {open === 'portraits' && <PortraitStudio status={status} onClose={() => setOpen(null)} />}
      {open === 'remove' && (
        <Confirm
          title="Remove your photo?"
          action="Remove photo"
          run={async () => {
            await sendJson('POST', '/profile/photo/clear');
            setSaid('Photo removed.');
            notifyDataChanged();
          }}
          onClose={() => setOpen(null)}
        >
          Your initial shows instead, in the menu and on the Family board. It can't be undone, but you can add a photo again.
        </Confirm>
      )}
    </Panel>
  );
}
