# Shared Resource Hour Calculator

My cousin bought a jetski with a friend, and he's not been getting his amount of time for his relative investment in the purchase. He's thinking of going to small claims. This is a little widget that would produce a chart with his hours owed/received with him only having to keep track of the hours he's received.

# How to Build

This was written in zig. With the right zig version, the user just needs to run `zig build` in order to produce the binary on their target system.

When going to https://ziglang.org/download/. This program should build on 0.16.

# How to Use

This is a small script that just runs and generates a csv for all dates that meet the user's window between their start date and the current date.

The user just needs to keep track of their hours that they have received in a similar situation. They keep track of the hours in a file named `adjustments.txt`. Populating the `adjustments.txt` would be one entry per line in the following format: YYYYMMDD,${hours}. An example entry would be a single line with a value: `20260220,4`.

WHOLE HOURS MUST BE USED - FRACTIONAL VALUES NOT YET SUPPPORTED.

# User Configurablity

There are four constants that can be modified to meet users relevant needs. 

### EPOCH_FOR_STARTING_POINT

This is the time that would be referenced as both the start date for the output file, and the time that will be referenced as the turnover time. (Default added was 20260107 3 AM). 3 AM was used to account for daylight savings time. Add or subtract an hour... the date of 01/07 would be unchanging.
This is in UTC time.

### TIME_ZONE_EPOCH_PADDING

This is a value to add to the UTC time to make clock calculations work with your respective time zone. 

### PERIOD_FOR_ENTRIES

When calculating entries, this field is the number of days when allotment resets. 

Ex: The target audience is supposed to get his use of the jetski once every 6 days. A 6 here correlates to this time frame. (If you have a more common X hours per week, this should be set to 7 before building)

### HOURS_PER_PERIOD

This is the number of hours that should be owed to the shared resource. DOES NOT SUPPORT FRACTIONAL VALUES.

# Future Improvements

These user configurable values should be command line arguments so user doesn't have to build again if their agreement is changed... maybe I'll do that.

Fractional values... more support could be added for that. 
