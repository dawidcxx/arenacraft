import { useEffect } from "react";
import { TournamentFundingProgress } from "@/components/TournamentFundingProgress";
import { euros, featuredFundraiser, fundingTotals } from "@/lib/tournamentFunding";
import { EVENT_TIME_ZONE } from "@/lib/tournaments";

const OBS_DATE_FORMAT = new Intl.DateTimeFormat("en-GB", {
  timeZone: EVENT_TIME_ZONE,
  day: "2-digit",
  month: "2-digit",
});

export function DonateObsPage() {
  useEffect(() => {
    document.body.classList.add("donate-obs");
    return () => document.body.classList.remove("donate-obs");
  }, []);

  const tournament = featuredFundraiser();
  const funding = tournament?.funding;

  if (tournament === undefined || funding === undefined) {
    return null;
  }

  const { pledged } = fundingTotals(funding);

  return (
    <main className="flex items-start justify-center p-2">
      <section
        aria-labelledby="fundraiser-title"
        className="w-full max-w-[480px] border-2 border-divider bg-surface px-3 py-2.5"
      >
        <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
          <h1 id="fundraiser-title" className="text-base leading-tight font-extrabold">
            {OBS_DATE_FORMAT.format(tournament.startsAt).replace("/", ".")} ·{" "}
            <span className="text-label">arenacraft.fun</span> tourney
          </h1>
          <p className="text-xs text-ink/75">
            <strong className="text-xl leading-none font-extrabold text-ink tabular-nums">
              {euros(pledged)}
            </strong>{" "}
            pledged
          </p>
        </div>
        <TournamentFundingProgress funding={funding} pledged={pledged} />
      </section>
    </main>
  );
}
