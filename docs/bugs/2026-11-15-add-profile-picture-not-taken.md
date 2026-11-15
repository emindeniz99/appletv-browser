# Add Profile did not take the picture or colour picked

Status: fixed (d9586e12, 16403d44)

Seen by the owner on the Apple TV (main `26040fe`, Release, a 3440 x
1440 monitor): in Add Profile, picking a picture (person, star, heart and
so on) or a colour did not take. The TV's screenshot showed no picture
marked as chosen, a check on the grey swatch, and focus on Add Profile.

**Reproduced** in the tvOS 27.2 simulator (`WB-Pool-tv2`), Debug and
Release, from Settings > Profiles > Add Profile. Down from the name field put focus on
the whole row of pictures (a `ListTableViewCell` 780 x 196 pt), never on
one picture; Right did nothing. Select on that row chose the book, the
last picture, and Select on the colour row chose the grey, the last
colour. That is the owner's screen: whatever was aimed at, the profile
got the book on grey. The new UI test
`ProfileTests/testPictureAndColourAreSaved` failed the same way in both
configurations: focus never reached `profiles.edit.symbol.3`.

**Cause.** Each picture and each colour was a `Button` with the system's
style inside one `Form` row. tvOS then makes the row the focusable thing,
and Select on the row runs every button in it in order, so the last one
always wins. Nothing showed which picture was chosen either: the buttons
carried the selected trait for VoiceOver and drew nothing.

**The screen in the screenshot** was the full-width form with the system's
title and no avatar beside it. That is Add Profile opened from the
profile picker ("Who's browsing?"), whose navigation did not draw list
panel pages; Settings > Profiles > Add Profile already had the list panel
layout. On the 3440 x 1440 monitor TV screenshots crop at the right and
bottom, so the form only seemed to run off the screen.

**Fix.**

- `d9586e12`: the pictures and colours use `ToolbarButtonStyle`, so each
  takes focus by itself with the light platter and Select chooses that
  one. The chosen picture shows the accent on its wash; the chosen colour
  keeps its checkmark.
- `16403d44`: the picker's Add Profile and Edit Profile set
  `drawsPanelPages`, so they are list panels as in Settings: the title
  centred, the list on the trailing half and the avatar on the leading
  half.

`testPictureAndColourAreSaved` picks a picture and a colour in Add
Profile, reads them back in Edit Profile, changes both there and reads
them again. It passed in Debug and Release, and ProfileTests passed 12 of
12 in Debug, tvOS 27.2 simulator (`WB-Pool-tv2`).

The phone's profile editor does not have the problem: its pictures and
colours are separate radio buttons with a drawn selected state, and
`scripts/remote/e2e-profiles.mts` already checks that the TV saves the
symbol and colour picked there.

**Same shape elsewhere:** an extension's Options and Popup shared one Form
row and Select opened both
([`2026-11-15-extension-pages-one-row.md`](2026-11-15-extension-pages-one-row.md)).
`lint:form-rows` now fails on the shape
([`testing.md`](../testing.md#rows-with-several-buttons)).
