// The portrait studio, a dialog opened from Profile's photo: reference photos of you, and likenesses made from them in
// the healthOS style on OpenAI (server/portraits.ts). A reference stays private: only you can open it, and it's sent to
// OpenAI only when you make a portrait from it. Nothing made here is used until you choose it with "Use this portrait",
// which cuts it out on this device and saves it as your profile photo (src/portraits.ts).
import { useEffect, useState } from 'react';
import type { AiStatus } from '../../../shared/ai.ts';
import { MAX_REFERENCES, type Portrait, type PortraitCreated, type PortraitList } from '../../../shared/portraits.ts';
import type { Status } from '../../../shared/types.ts';
import { fmtDate, notifyDataChanged, sendJson, useApi } from '../../lib.ts';
import { isImageFile, makeProfilePhoto, portraitImage, shrinkReference, uploadReference } from '../../portraits.ts';
import { Confirm, DropZone, Loading, Notice, Problem, Sheet, useAction } from '../../ui/ui.tsx';

/** How often the list is checked while a portrait is being made. */
const POLL_MS = 3500;

const day = (p: Portrait) => fmtDate(new Date(p.createdAt).toLocaleDateString('en-CA'));

export function PortraitStudio({ status, onClose }: { status: Status; onClose: () => void }) {
  const { data, error, reload } = useApi<PortraitList>('/portraits');
  const { data: ai } = useApi<AiStatus>('/ai');
  const save = useAction();
  /** What the last action was about ('add', or a picture's id) and the step it's at: its words go beside that. */
  const [at, setAt] = useState('');
  const [step, setStep] = useState('');
  const [asking, setAsking] = useState<{ p: Portrait; to: 'use' | 'delete' } | null>(null);

  const portraits = data?.portraits ?? [];
  const references = portraits.filter((p) => p.kind === 'reference');
  const made = portraits.filter((p) => p.kind === 'generated');
  const making = made.some((p) => p.status === 'pending');
  const orphans = made.filter((p) => !references.some((r) => r.id === p.referenceId));

  // While one is being made, check now and then; the server says ready or failed.
  useEffect(() => {
    if (!making) return;
    const timer = setInterval(reload, POLL_MS);
    return () => clearInterval(timer);
  }, [making, reload]);

  function run(about: string, first: string, work: () => Promise<unknown>) {
    setAt(about);
    setStep(first);
    // Even a failure can leave something changed (the photo saved, but not marked as in use), so it's read again.
    void save.run(() => work().finally(notifyDataChanged));
  }
  const said = (about: string) =>
    at !== about ? null : save.busy ? (
      <p className="small quiet" role="status">
        {step}
      </p>
    ) : (
      <Problem>{save.error}</Problem>
    );

  const add = ([file]: File[]) =>
    run('add', 'Adding your photo…', async () => {
      if (!isImageFile(file)) throw new Error('Choose an image file (JPEG or PNG).');
      const { input } = await shrinkReference(file).catch(() => {
        throw new Error("That photo couldn't be opened here. Try a JPEG or PNG.");
      });
      await uploadReference(input);
    });
  const make = (ref: Portrait) => run(ref.id, 'Starting…', () => sendJson<PortraitCreated>('POST', '/portraits/generate', { referenceId: ref.id }));
  const use = (p: Portrait) => run(p.id, 'Loading your portrait…', () => makeProfilePhoto(p, setStep));

  const canMake = data?.canGenerate ?? false;
  // Honest about whose OpenAI account a photo goes to: the person's own key, or this server's.
  const whose = canMake && !ai?.keys.some((k) => k.provider === 'openai') ? "this healthOS server's key" : 'your own key';

  const tiles = (list: Portrait[]) =>
    list.length > 0 && (
      <ul className="portraits">
        {list.map((p) => (
          <li key={p.id} className="stack-tight">
            <div className="portrait">
              {p.status === 'ready' ? (
                <img src={portraitImage(p)} alt={`Your portrait from ${day(p)}`} loading="lazy" />
              ) : p.status === 'pending' ? (
                <p className="small quiet" role="status">
                  Making your portrait… This can take a minute.
                </p>
              ) : (
                <p className="small is-error">{p.error || "This portrait couldn't be made. Try again."}</p>
              )}
            </div>
            {said(p.id)}
            <div className="line">
              {p.id === data?.chosen ? (
                <span className="chip">In use</span>
              ) : (
                p.status === 'ready' && (
                  <button type="button" className="btn btn-small" disabled={save.busy} onClick={() => (status.photo ? setAsking({ p, to: 'use' }) : use(p))}>
                    Use this portrait
                  </button>
                )
              )}
              <button type="button" className="btn btn-small btn-danger" disabled={save.busy} onClick={() => setAsking({ p, to: 'delete' })} aria-label={`Delete the portrait from ${day(p)}`}>
                Delete
              </button>
            </div>
          </li>
        ))}
      </ul>
    );

  return (
    <Sheet title="Your portrait photos" size="lg" onClose={onClose}>
      <div className="stack-tight">
        <p>Add a photo of yourself, and healthOS makes a portrait from it. Nothing you make here is used until you choose it.</p>
        <p className="small quiet">Your photos are kept in your healthOS account, where only you can open them. One goes to OpenAI, on {whose}, only when you make a portrait from it.</p>
      </div>
      {!data ? (
        <Loading error={error} what="your portrait photos" />
      ) : (
        <>
          {!canMake && (
            <Notice
              icon="shield"
              action={
                ai?.byok && (
                  <a className="btn btn-small" href="#/profile?connect=openai" onClick={onClose}>
                    Connect your OpenAI key
                  </a>
                )
              }
            >
              {ai && !ai.byok ? "Making a portrait needs an OpenAI key, and storing your own key isn't available on this server." : 'Making a portrait needs your OpenAI key.'}
            </Notice>
          )}
          {references.map((ref) => {
            const fromIt = made.filter((p) => p.referenceId === ref.id);
            return (
              <section key={ref.id} className="stack-tight">
                <div className="row portrait-source">
                  <img src={portraitImage(ref)} alt="" loading="lazy" />
                  <div className="row-text">
                    <h3>Your photo from {day(ref)}</h3>
                    <small>Only you can see it</small>
                  </div>
                  <div className="line">
                    <button type="button" className="btn btn-small" disabled={!canMake || making || save.busy} onClick={() => make(ref)}>
                      {fromIt.some((p) => p.status === 'pending') ? 'Making…' : 'Make my portrait'}
                    </button>
                    <button type="button" className="btn btn-small btn-danger" disabled={save.busy} onClick={() => setAsking({ p: ref, to: 'delete' })} aria-label={`Delete your photo from ${day(ref)}`}>
                      Delete
                    </button>
                  </div>
                </div>
                {said(ref.id)}
                {tiles(fromIt)}
              </section>
            );
          })}
          {orphans.length > 0 && (
            <section className="stack-tight">
              <h3>From photos you've deleted</h3>
              {tiles(orphans)}
            </section>
          )}
          {references.length < MAX_REFERENCES ? (
            <DropZone button={references.length ? 'Add another photo' : 'Add a photo'} hint="A clear photo of just you, best from head to toe and facing the camera." accept="image/*,.heic,.heif" disabled={save.busy} onFiles={add} />
          ) : (
            <p className="quiet">You have {MAX_REFERENCES} photos, the most there can be. Delete one to add another.</p>
          )}
          {said('add')}
        </>
      )}
      {asking && (
        <Confirm
          title={asking.to === 'use' ? 'Use this portrait as your photo?' : asking.p.kind === 'reference' ? 'Delete this photo?' : 'Delete this portrait?'}
          action={asking.to === 'use' ? 'Use this portrait' : asking.p.kind === 'reference' ? 'Delete photo' : 'Delete portrait'}
          onClose={() => setAsking(null)}
          run={async () => {
            // Cutting it out takes a while: how that goes shows beside the portrait, not here.
            if (asking.to === 'use') return use(asking.p);
            await sendJson('DELETE', `/portraits/${encodeURIComponent(asking.p.id)}`);
            notifyDataChanged();
          }}
        >
          {asking.to === 'use'
            ? "It replaces the photo you have now, which can't be brought back."
            : asking.p.kind === 'reference'
              ? "It can't be undone. Portraits already made from it stay until you delete them."
              : asking.p.id === data?.chosen
                ? "It can't be undone. Your profile photo made from it stays, and you can remove that in Profile."
                : "It can't be undone."}
        </Confirm>
      )}
    </Sheet>
  );
}
