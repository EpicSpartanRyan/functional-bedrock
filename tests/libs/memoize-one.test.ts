import memoizeOne from "memoize-one";
import { describe, expect, it, vi } from "vitest";

describe("memoize-one", () => {
  it("reuses the last result for identical arguments", () => {
    const compute = vi.fn((x: number) => x * 2);
    const memoized = memoizeOne(compute);

    expect(memoized(21)).toBe(42);
    expect(memoized(21)).toBe(42);
    expect(compute).toHaveBeenCalledTimes(1);
  });

  it("recomputes when arguments change", () => {
    const compute = vi.fn((x: number) => x * 2);
    const memoized = memoizeOne(compute);

    memoized(1);
    memoized(2);
    memoized(1);
    expect(compute).toHaveBeenCalledTimes(3);
  });
});
