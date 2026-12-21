import { FESTIVAL } from '../../server/shared.mjs'

// Coupons are valid 1 Jan – 31 Mar 2027 (changed 21 Dec 2026); the lucky draw follows. Prizes still to be announced.
// Name and labels live in server/shared.mjs, so coupons drawn by the server say the same.
export const festival = {
  ...FESTIVAL,
  start: new Date('2027-01-01T00:00:00+05:30'),
  end: new Date('2027-03-31T23:59:59+05:30'),
  christmas: new Date('2026-12-25T00:00:00+05:30'),
  newYear: new Date('2027-01-01T00:00:00+05:30'),
}

export type PickIcon = 'gift' | 'party' | 'cake' | 'phone' | 'sparkles' | 'camera'

/** Seasonal shopping ideas — each links to shops that already sell these things. */
export const seasonPicks: { title: string; detail: string; icon: PickIcon; shopIds: string[] }[] = [
  { title: 'Christmas gifts', detail: 'Gift hampers, mementos and personalised prints', icon: 'gift', shopIds: ['uniqgift', 'aura', 'oswa'] },
  { title: 'Party wear', detail: 'Outfits and footwear for carols, parties and New Year night', icon: 'party', shopIds: ['plazi', 'kunuk', 'man-street', 'error-44', 'shoe-planet'] },
  { title: 'Cakes and festive groceries', detail: 'Everything for the Christmas table', icon: 'cake', shopIds: ['carrefresh'] },
  { title: 'New phone for the new year', detail: 'Upgrade, exchange or repair before 2027', icon: 'phone', shopIds: ['classic-shopee', 'ideal-mobiles'] },
  { title: 'Party makeover', detail: 'Hair, makeup and a little sparkle', icon: 'sparkles', shopIds: ['highness', 'kajal', 'doniya-silver'] },
  { title: 'Family photos', detail: 'Christmas and New Year portraits', icon: 'camera', shopIds: ['meow'] },
]
