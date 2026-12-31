# AOK-DaysThere

A Mac app that reads the dates and locations in your Photos library and works out which country you were in each day. Needs macOS 26 or later and Xcode.

[Support](https://emkey1.github.io/AOK-DaysThere/) · [Privacy policy](https://emkey1.github.io/AOK-DaysThere/privacy/). Both pages are in `docs`.

    ./build.sh run     # build and open
    swift test         # test the counting rules

## How days are counted

- A day counts for a country if any located photo was taken there that day, using the local date where it was taken. A travel day can count for two countries.
- A day with no located photos is **likely** if the photos before and after are from the same country and the gap is no longer than the "Fill gaps up to" setting (14 days at first). Otherwise it is **unknown** and is not counted.
- **Midnights** counts days that ended in the country. It needs the last photo before midnight and the next one after it to agree.
- With no signal, phones stamp photos with an old position. The app goes by when that position was recorded, not when the photo was taken, so a stale position counts for the day you were really there.
- Positions vaguer than 10 km are used only on days with nothing better.
- Days that would need faster-than-airliner travel are flagged. The usual cause is a photo somebody else took.
- States and counties use whatever Apple Maps calls them, such as England and Oxfordshire or Colorado and Denver County. A likely day is given a state or county only if the photos on both sides agree on it.
- Photos over open water are counted as "at sea or in the air", not as a country, unless a photo on land within 22 km was taken less than a day apart.
- On a ship, phones can take the ship's Wi-Fi for its home port. A far-off position between two that a ship could have sailed between, at least one of them on the water, is set aside and not counted.
- Screenshots and shared albums are skipped. Photos added by other people to an iCloud Shared Photo Library cannot be told apart from yours, and neither can photos you saved from messages.

You can correct any day by hand, including to "at sea or in the air", and corrections beat photos.

## New photos

New photos are added by themselves while the app is open, a few seconds after they reach the Photos library on this Mac. Photos taken on a phone have to arrive through iCloud first. To read the whole library again at once, click the circular arrow at the top right or press ⌘R.

## The Schengen limit

Visitors may spend 90 days in any 180 in the Schengen Area. The gauge under the list of countries shows how many you have used as of today, and turns yellow with 15 or fewer left and red when over. Click it for the details, including the last day you could stay.

- Any part of a day counts, so days of arrival and departure both do. Likely days count too.
- A gap between photos in two different Schengen countries counts as likely days in the zone, though not in either country.
- The 29 members are those of 2026, and are used for earlier years as well. Monaco, San Marino and the Vatican are included because there are no border checks. Overseas territories are not.
- It cannot know about residence permits, long-stay visas or EU citizenship, and it is not official. The European Commission has a [calculator](https://home-affairs.ec.europa.eu/policies/schengen/border-crossing/short-stay-calculator_en).

## Looking at photos

Choose Photos at the top of the window to see everything from one country, state or county, grouped by day. Click a photo and press ⌘C to copy it, then paste it into Finder, Mail or another app. Double-click a photo to open it. Left and right arrows move through the list, Esc closes, and pinching or double-clicking zooms.

The viewer shows the best copy on this Mac. With Optimize Mac Storage on, that is often smaller than the original. The original is fetched from iCloud only when you click Download Original.

To see every photo taken at one spot, right-click a photo and choose Show Photos Taken Here, or click the pin in the viewer. The slider sets how far around to look, from 30 feet to 3 miles (10 m to 5 km). It covers all dates, whatever is chosen in the main window. Phones can be off by 50 m or more, especially indoors, so a wider circle can also catch the place next door.

## Privacy

Photos never leave the Mac. To name places, the app sends Apple Maps the centre of each 1-2 km square that contains a photo, or a photo's position rounded to about 100 m when that centre is water. Near a land border this rounding can pick the wrong side.

The app runs in Apple's sandbox. Looked-up places and corrections are saved in `~/Library/Containers/com.oneopa.AOK-DaysThere/Data/Library/Application Support/AOK-DaysThere/data.json`. Data from before the app had a sandbox (`~/Library/Application Support/WhereWasI`) is moved there the first time it opens.

## Releases

`build.sh` makes a copy for this Mac. `scripts/release.sh` makes the ones for other people, notarized for sharing directly or packaged for TestFlight, from `Xcode/AOK-DaysThere.xcodeproj`. The steps are at the top of the script.

`scripts/screenshots.sh` makes the App Store pictures from invented sample trips, and `scripts/upload-screenshots.py` adds them to the draft in App Store Connect. To see the sample trips yourself, run `open -a AOK-DaysThere --args --demo`.
