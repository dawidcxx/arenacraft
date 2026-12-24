import { Link } from "react-router-dom";
import { ClassIcon } from "@/components/ClassIcon";
import { PageHero } from "@/components/PageHero";
import { TournamentFundingProgress } from "@/components/TournamentFundingProgress";
import { DISCORD_URL } from "@/lib/site";
import { euros, featuredFundraiser, fundingTotals, PAST_PRIZES } from "@/lib/tournamentFunding";
import { pledgeDateLabel, tournamentStatus } from "@/lib/tournaments";

export function DonatePage() {
  const tournament = featuredFundraiser();
  const funding = tournament?.funding;

  if (tournament === undefined || funding === undefined) {
    return (
      <>
        <PageHero eyebrow="Tourney prize pools" title="Donate" />
        <p className="border-b-2 border-divider p-4">There’s no fundraiser open right now.</p>
        <PastPrizes />
      </>
    );
  }

  const open = tournamentStatus(tournament) === "upcoming";
  const { pledged, rollover } = fundingTotals(funding);
  const pledges = funding.pledges.toSorted(
    (a, b) => Date.parse(b.pledgedAt) - Date.parse(a.pledgedAt),
  );

  return (
    <>
      <PageHero eyebrow="Tourney prize pools" title="Donate" />
      <section aria-labelledby="funding-title" className="border-b-2 border-divider">
        <div className="grid gap-5 p-4 py-6 sm:p-6">
          <div>
            <h2
              id="funding-title"
              className="text-[clamp(2rem,5vw,3.5rem)] leading-none font-extrabold tracking-[-0.04em]"
            >
              {tournament.title}
            </h2>
            <p className="mt-2 flex flex-wrap items-baseline gap-x-3 gap-y-1">
              <strong className="font-extrabold text-label">{tournament.date}</strong>
              <span className="text-sm text-ink/75">{tournament.format}</span>
            </p>
          </div>

          <div>
            <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
              <span className="text-[clamp(3rem,8vw,5rem)] leading-none font-extrabold tracking-[-0.05em] tabular-nums">
                {euros(pledged)}
              </span>
              <span className="text-base text-ink/70">pledged</span>
            </div>
            <TournamentFundingProgress funding={funding} pledged={pledged} />
          </div>

          <p className="flex items-start gap-1.5 text-xs text-ink/70 italic">
            <span aria-hidden="true" className="font-bold text-label">*</span>
            <span>
              Anything above {euros(funding.cap)} goes toward future tourneys.
              {rollover > 0 && ` ${euros(rollover)} set aside.`}
            </span>
          </p>
        </div>
      </section>

      <div className="grid border-b-2 border-divider md:grid-cols-2">
        <section aria-labelledby="pledges-title" className="px-4 py-4 sm:px-6">
          <h2 id="pledges-title" className="text-xs font-bold tracking-[0.08em] text-label uppercase">
            Pledge log
          </h2>
          <ul className="mt-1 divide-y divide-divider">
            {pledges.map((pledge) => (
              <li key={pledge.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-1.5 text-sm">
                <time dateTime={pledge.pledgedAt} className="basis-full text-xs text-ink/70 sm:basis-auto">
                  {pledgeDateLabel(pledge.pledgedAt)}
                </time>
                <span className="flex min-w-0 flex-1 items-center gap-1.5">
                  {pledge.name === null ? (
                    <span
                      role="img"
                      aria-label="Class undisclosed"
                      className="grid size-4 shrink-0 place-items-center rounded-full bg-surface-raised text-xs font-bold text-label ring-1 ring-divider"
                    >
                      ?
                    </span>
                  ) : (
                    <span role="img" aria-label={pledge.wowClass} title={pledge.wowClass}>
                      <ClassIcon wowClass={pledge.wowClass} className="size-4" />
                    </span>
                  )}
                  <span className="break-all">{pledge.name ?? "Anonymous"}</span>
                </span>
                <span className="font-bold tabular-nums">{euros(pledge.amount)}</span>
              </li>
            ))}
          </ul>
          {pledges.length === 0 && <p className="text-sm text-ink/70">No pledges yet.</p>}
        </section>
        <div className="order-first grid content-start gap-2 border-b border-divider bg-surface-raised p-4 sm:px-6 md:order-none md:border-b-0 md:border-l-2">
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
            {open ? (
              <a
                href="https://paypal.me/dawidcxx"
                className="bg-accent px-4 py-2 text-sm font-extrabold text-white hover:brightness-110"
              >
                Chip in via PayPal →
              </a>
            ) : (
              <p className="text-sm font-bold">Fundraiser closed</p>
            )}
            <Link to="/tournaments" className="text-sm font-bold text-label hover:underline">
              Tourney details →
            </Link>
          </div>
          {open && (
            <p className="text-sm text-ink/75">
              For Revolut, DM Diel or Randomsheep on{" "}
              <a href={DISCORD_URL} className="font-bold text-label hover:underline">Discord</a>{" "}
              for the IBAN.
            </p>
          )}
        </div>
      </div>

      <PastPrizes />
    </>
  );
}

function PastPrizes() {
  return (
    <section aria-labelledby="past-prizes-title" className="border-b-2 border-divider px-4 py-5">
      <h2 id="past-prizes-title" className="text-[28px] font-extrabold">{euros(PAST_PRIZES)} in past prizes</h2>
      <Link to="/donate-obs" className="mt-2 inline-block text-xs text-ink/70 hover:text-label hover:underline">
        OBS fundraiser widget
      </Link>
    </section>
  );
}
