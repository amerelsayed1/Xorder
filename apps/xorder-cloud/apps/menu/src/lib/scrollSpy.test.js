import { describe, expect, it } from 'vitest'
import { pickActiveSection, nextActiveSection } from './scrollSpy.js'

// Section tops in viewport pixels; the activation line sits under the toolbar.
const LINE = 100
const at = (...tops) => tops.map((top, i) => ({ id: ['offers', 'cat-1', 'cat-2', 'cat-3'][i], top }))

describe('pickActiveSection', () => {
    it('is the last section whose top has passed the line', () => {
        expect(pickActiveSection(at(-500, 40, 400), LINE)).toBe('cat-1')
    })
    it('is the first section at the top of the page', () => {
        expect(pickActiveSection(at(150, 600, 1200), LINE)).toBe('offers')
    })
    it('is empty with no sections', () => {
        expect(pickActiveSection([], LINE)).toBe('')
    })
})

describe('nextActiveSection (XORD-051 / XORD-095)', () => {
    it('reports the visible section whenever it differs from the highlighted pill', () => {
        expect(nextActiveSection({ sections: at(-500, 40, 400), line: LINE, locked: false, current: 'offers' })).toBe('cat-1')
    })
    it('reports nothing when the highlighted pill is already right', () => {
        expect(nextActiveSection({ sections: at(-500, 40, 400), line: LINE, locked: false, current: 'cat-1' })).toBeNull()
    })
    it('stays quiet while a tap-jump animates', () => {
        expect(nextActiveSection({ sections: at(150, 600), line: LINE, locked: true, current: 'cat-1' })).toBeNull()
    })
    it('brings the pill back to the first section after a tap moved it and the diner scrolled back up', () => {
        // The spy last reported "offers"; a tap then set the pill to cat-2 on a
        // menu too short for cat-2 to reach the line. Back at the top the spy
        // computes "offers" again: it must still be reported, because the pill
        // shows cat-2. (It used to be compared with the spy's own last report,
        // which was also "offers", so nothing was sent and the pill stuck.)
        const first = nextActiveSection({ sections: at(150, 600, 900), line: LINE, locked: false, current: '' })
        expect(first).toBe('offers')
        const afterTapAndScrollUp = nextActiveSection({ sections: at(150, 600, 900), line: LINE, locked: false, current: 'cat-2' })
        expect(afterTapAndScrollUp).toBe('offers')
    })
})
