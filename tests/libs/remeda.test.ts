import { filter, groupBy, map, pipe, sortBy } from "remeda";
import { describe, expect, it } from "vitest";

describe("remeda", () => {
  it("pipes typed transformations", () => {
    const result = pipe(
      [1, 2, 3, 4, 5],
      filter((x) => x % 2 === 0),
      map((x) => x * 10)
    );
    expect(result).toEqual([20, 40]);
  });

  it("groups and sorts records", () => {
    const players = [
      { name: "Alex", guild: "Nyx", level: 3 },
      { name: "Sam", guild: "Nyx", level: 7 },
      { name: "Jo", guild: "Sol", level: 5 },
    ];
    const byGuild = groupBy(players, (p) => p.guild);
    expect(byGuild.Nyx?.map((p) => p.name)).toEqual(["Alex", "Sam"]);
    expect(sortBy(players, (p) => p.level).map((p) => p.name)).toEqual(["Alex", "Jo", "Sam"]);
  });
});
