// Home's choices: which readings and extras it shows. The same choices as Profile's, for Home only.
import type { Status } from '../../../shared/types.ts';
import { Problem, Sheet } from '../../ui/ui.tsx';
import { CardChoices, useOwnCardEditor } from '../CardChoices.tsx';

export function EditWidgets({ status, reload, onClose }: { status: Status; reload: () => void; onClose: () => void }) {
  const cards = useOwnCardEditor(status.settings, reload);
  return (
    <Sheet
      title="Choose what Home shows"
      size="sm"
      onClose={onClose}
      footer={
        <>
          <a className="btn btn-plain" href="#/profile?tab=show" onClick={onClose}>
            Every page's choices
          </a>
          <button type="button" className="btn btn-primary" onClick={onClose}>
            Done
          </button>
        </>
      }
    >
      <p className="quiet">Hiding something only changes the page. Your data stays.</p>
      <CardChoices lists={cards.lists} onToggle={cards.toggle} idPrefix="widgets" nutrition={status.settings.nutrition} page="home" />
      <Problem>{cards.error}</Problem>
    </Sheet>
  );
}
