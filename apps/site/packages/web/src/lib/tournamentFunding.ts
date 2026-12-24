import { HALL_OF_FAME } from "./hallOfFame";
import { TOURNAMENTS, tournamentStatus, type TournamentFunding } from "./tournaments";

const euroFormat = new Intl.NumberFormat("en-IE", {
  style: "currency",
  currency: "EUR",
  minimumFractionDigits: 0,
});

export function euros(amount: number): string {
  return euroFormat.format(amount);
}

export function featuredFundraiser() {
  const campaigns = TOURNAMENTS.filter((tournament) => tournament.funding !== undefined);
  return campaigns.find((event) => tournamentStatus(event) === "upcoming") ?? campaigns.at(-1);
}

export function fundingTotals(funding: TournamentFunding) {
  const cents = funding.pledges.reduce((sum, pledge) => sum + Math.round(pledge.amount * 100), 0);
  const pledged = cents / 100;

  return {
    pledged,
    pool: Math.min(pledged, funding.cap),
    rollover: Math.max(0, cents - Math.round(funding.cap * 100)) / 100,
    shortfall: Math.max(0, Math.round(funding.minimum * 100) - cents) / 100,
  };
}

// Count each completed event once, including listed lottery prizes. The
// unannounced November event has no calendar record, so use its Hall of Fame prize.
export const PAST_PRIZES = HALL_OF_FAME.reduce((total, champion) => {
  const tournament = TOURNAMENTS.find(({ id }) => id === champion.id);
  const amounts = tournament?.prizes.length
    ? tournament.prizes.map(({ amount }) => amount)
    : [champion.prize, champion.runnerUp?.prize].filter((amount) => amount !== undefined);

  return total + amounts.reduce((sum, amount) => sum + Number(amount.replace(/ EUR$/, "")), 0);
}, 0);
