import { produce } from "immer";

/**
 * Example pure state machine: a tick counter with the last player who
 * joined. The shell feeds it events and performs the effects the new
 * state implies (announcements, forms); the transition itself is a
 * pure function, tested in tests/counter.test.ts.
 */
export interface CounterState {
  readonly count: number;
  readonly lastPlayerName: string | null;
}

export const initialCounterState: CounterState = { count: 0, lastPlayerName: null };

export type CounterEvent =
  | { readonly type: "tick" }
  | { readonly type: "player-joined"; readonly playerName: string }
  | { readonly type: "reset" };

export function stepCounter(state: CounterState, event: CounterEvent): CounterState {
  return produce(state, (draft) => {
    switch (event.type) {
      case "tick":
        draft.count += 1;
        break;
      case "player-joined":
        draft.lastPlayerName = event.playerName;
        break;
      case "reset":
        draft.count = 0;
        draft.lastPlayerName = null;
        break;
    }
  });
}
