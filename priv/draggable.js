// Pointer-based sortable list for the voter's ranked-choice candidates.
//
// The markup is rendered by the Lustre server component; this module only
// moves the existing DOM nodes while dragging and dispatches a single
// `candidate-order` event on drop. The server component handles that event,
// updates its model, and re-renders the keyed list.
//
// While dragging, a clone of the row floats under the pointer and the real row
// becomes a dashed placeholder that shuffles through the list.

const host = document.querySelector('#server-component');
const attached = new WeakSet();

function setup() {
  const root = host?.shadowRoot;
  if (!root || attached.has(root)) return;
  attached.add(root);

  let item = null;
  let list = null;
  let ghost = null;
  let grabOffsetX = 0;
  let grabOffsetY = 0;
  let moved = false;

  root.addEventListener('pointerdown', (event) => {
    // Ignore secondary buttons and additional fingers.
    if (item) return;
    if (event.pointerType === 'mouse' && event.button !== 0) return;

    const candidate = event.target.closest?.('.ranked-candidate');
    if (!candidate || !root.contains(candidate)) return;

    // Touch gestures must start on the handle so the page can still scroll
    // when the user swipes anywhere else on a row. Mouse and pen can drag
    // from anywhere on the row.
    if (event.pointerType === 'touch' && !event.target.closest?.('.drag-handle')) {
      return;
    }

    const container = candidate.closest('.ranked-candidates');
    if (!container) return;

    event.preventDefault();

    const rect = candidate.getBoundingClientRect();

    item = candidate;
    list = container;
    moved = false;
    grabOffsetX = event.clientX - rect.left;
    grabOffsetY = event.clientY - rect.top;

    ghost = item.cloneNode(true);
    ghost.classList.remove('dragging');
    ghost.classList.add('ranked-ghost');
    ghost.style.left = `${rect.left}px`;
    ghost.style.top = `${rect.top}px`;
    ghost.style.width = `${rect.width}px`;
    ghost.style.height = `${rect.height}px`;
    document.body.appendChild(ghost);

    item.classList.add('dragging');
    item.setPointerCapture(event.pointerId);

    window.addEventListener('pointermove', onPointerMove);
    window.addEventListener('pointerup', onPointerUp);
    window.addEventListener('pointercancel', onPointerUp);
  });

  function onPointerMove(event) {
    if (!item || !item.isConnected) return;

    if (ghost) {
      ghost.style.left = `${event.clientX - grabOffsetX}px`;
      ghost.style.top = `${event.clientY - grabOffsetY}px`;
    }

    const siblings = [...list.querySelectorAll('.ranked-candidate')].filter(
      (element) => element !== item,
    );

    const over = siblings.find((element) => {
      const rect = element.getBoundingClientRect();
      return event.clientY >= rect.top && event.clientY <= rect.bottom;
    });

    if (over) {
      const rect = over.getBoundingClientRect();
      const after = event.clientY > rect.top + rect.height / 2;
      list.insertBefore(item, after ? over.nextSibling : over);
      moved = true;
      return;
    }

    const listRect = list.getBoundingClientRect();

    if (event.clientY < listRect.top && list.firstElementChild !== item) {
      list.insertBefore(item, list.firstElementChild);
      moved = true;
    } else if (event.clientY > listRect.bottom && list.lastElementChild !== item) {
      list.appendChild(item);
      moved = true;
    }
  }

  function onPointerUp(event) {
    window.removeEventListener('pointermove', onPointerMove);
    window.removeEventListener('pointerup', onPointerUp);
    window.removeEventListener('pointercancel', onPointerUp);

    const cancelled = event?.type === 'pointercancel';

    if (!item) {
      ghost?.remove();
      ghost = null;
      return;
    }

    const finishedItem = item;
    const finishedList = list;
    const changed = moved && !cancelled && finishedList?.isConnected;

    item = null;
    list = null;
    moved = false;

    if (ghost) {
      const settlingGhost = ghost;
      ghost = null;

      if (!changed) {
        settlingGhost.remove();
        finishedItem.classList.remove('dragging');
      } else {
        const target = finishedItem.getBoundingClientRect();

        settlingGhost.style.transition =
          'left 120ms ease, top 120ms ease, transform 120ms ease, box-shadow 120ms ease';
        settlingGhost.style.left = `${target.left}px`;
        settlingGhost.style.top = `${target.top}px`;
        settlingGhost.style.transform = 'none';
        settlingGhost.style.boxShadow = '0 4px 12px rgba(15, 23, 42, 0.12)';

        window.setTimeout(() => {
          settlingGhost.remove();
          finishedItem.classList.remove('dragging');
        }, 130);
      }
    } else {
      finishedItem.classList.remove('dragging');
    }

    if (!changed) return;

    const ids = [...finishedList.querySelectorAll('.ranked-candidate')].map(
      (element) => element.dataset.candidateId,
    );

    finishedList.dispatchEvent(
      new CustomEvent('candidate-order', {
        detail: ids,
        bubbles: true,
        composed: true,
      }),
    );
  }
}

if (host) {
  setup();
  host.addEventListener('lustre:mount', setup);
}