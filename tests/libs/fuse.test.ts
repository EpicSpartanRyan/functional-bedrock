import Fuse from "fuse.js";
import { describe, expect, it } from "vitest";

describe("fuse.js", () => {
  const items = [{ name: "Diamond Sword" }, { name: "Iron Pickaxe" }, { name: "Golden Apple" }];
  const fuse = new Fuse(items, { keys: ["name"] });

  it("finds entries despite typos", () => {
    expect(fuse.search("dimond swrd")[0]?.item.name).toBe("Diamond Sword");
    expect(fuse.search("golden aple")[0]?.item.name).toBe("Golden Apple");
  });

  it("returns nothing for unrelated queries", () => {
    expect(fuse.search("zzzzqqqq")).toEqual([]);
  });
});
