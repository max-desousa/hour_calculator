const std = @import("std");

const LineEntry = struct {
    date_string : []u8,
    hours_owed : u8,
    hours_received : u8,
};

const EPOCH_FOR_STARTING_POINT : i64 = 1767754800; //epoch time for starting point 2026/01/07.
                                                   //used 3am to account for fluctuating daylight
                                                   //savings without having to program it. 
const EPOCH_FOR_STARTING_POINT_MILIS : i64 = EPOCH_FOR_STARTING_POINT * 1_000;

const PERIOD_FOR_ENTRIES : u8 = 6; //This is in days

const SECONDS_PER_DAY : u64 = 24 * 60 * 60;
const MILIS_PER_DAY : u64 = SECONDS_PER_DAY * 1_000;

pub fn main(init: std.process.Init) !void {
    var entries_for_adjustments : std.ArrayList(LineEntry) = .empty;
    defer {
        for (entries_for_adjustments.items) |entry| {
            init.gpa.free(entry.date_string);
        }
        entries_for_adjustments.deinit(init.gpa);
    }

    var entries_for_output : std.ArrayList(LineEntry) = .empty;
    defer {
        for (entries_for_output.items) |entry| {
            init.gpa.free(entry.date_string);
        }
        entries_for_output.deinit(init.gpa);
    }

    try process_adjustments(
        init.io,
        init.gpa,
        &entries_for_adjustments,
    );

    for (entries_for_adjustments.items, 0..) |entry, i| {
        std.debug.print("Adjustment #{d}\n", .{i});
        std.debug.print("\tdate string = {s}\n", .{ entry.date_string });
        std.debug.print("\thours received = {d}\n", .{ entry.hours_received });
        std.debug.print("\thours owed = {d}\n", .{ entry.hours_owed });
    }


    try calculate_output_entries(
        init.io,
        init.gpa,
        &entries_for_output,
        &entries_for_adjustments,
    );
    
    for (entries_for_output.items, 0..) |entry, i| {
        std.debug.print("Adjustment #{d}\n", .{i});
        std.debug.print("\tdate string = {s}\n", .{ entry.date_string });
        std.debug.print("\thours received = {d}\n", .{ entry.hours_received });
        std.debug.print("\thours owed = {d}\n", .{ entry.hours_owed });
    }

    try write_to_output_file(
        init.io,
        init.gpa,
        &entries_for_output,
    );
}

fn process_adjustments(
    io : std.Io,
    allocator : std.mem.Allocator,
    entries : *std.ArrayList(LineEntry),
) !void {
    //Start by opening the adjustments file.
    var adjustments_file = std.Io.Dir.openFile(
        .cwd(),
        io,
        "adjustments.txt",
        .{
            .allow_directory = false
        }
    ) catch |err| {
        if (error.FileNotFound != err) {
            std.log.err("Could not open \"adjustments.txt\" due to error: {any}... aborting", .{err});
            return err;
        }
        else return;
    };
    defer adjustments_file.close(io);

    var reader_buffer : [128]u8 = undefined;
    var adjustments_reader = adjustments_file.reader(io, &reader_buffer);
    
    while (adjustments_reader.interface.takeDelimiter('\n')) |nullable_entry| {
        const entry = nullable_entry orelse break;
        const date_string, const hour_string = std.mem.cut(
            u8,
            entry,
            ",",
        ) orelse {
            std.log.err("There was an error splitting a line in the adjustments file around a comma. Make sure adjustments_file is accurate.", .{});
            return;
        };
        const allocated_date_string = try allocator.dupe(u8, date_string);
        errdefer allocator.free(allocated_date_string);

        const received_hours = std.fmt.parseInt(u8, hour_string, 10) catch |err| {
            std.log.err("Error converting your adjusted hours for datestring:{s}. Error code: \"{any}\"... aborting", .{date_string, err});
            return err;
        };
        try entries.append(
            allocator, 
            .{
                .date_string = allocated_date_string,
                .hours_owed = 0,
                .hours_received = received_hours,
            }
        );
    }
    else |err| {
        std.log.err("Error reading adjustments file contents. Error code: \"{any}\"...  aborting", .{err});
        return err;
    }
}


fn calculate_output_entries(
    io : std.Io,
    allocator : std.mem.Allocator,
    output_entries : *std.ArrayList(LineEntry),
    adjustment_entries : *std.ArrayList(LineEntry),
) !void {
    _ = &adjustment_entries;
    //var day_of_evaluation = EPOCH_FOR_STARTING_POINT;
    var day_of_evaluation :u64 = 1767754800;
    const today = std.Io.Clock.now(.real, io).toSeconds();

    while (day_of_evaluation < today) : (day_of_evaluation += (PERIOD_FOR_ENTRIES * SECONDS_PER_DAY)) {
        const epoch_seconds : std.time.epoch.EpochSeconds = .{ .secs = @as(u64, day_of_evaluation) };
        const epoch_day = epoch_seconds.getEpochDay();
        const year_and_day = epoch_day.calculateYearDay();
        const month_and_day = year_and_day.calculateMonthDay();
        const year = year_and_day.year;
        const month = month_and_day.month.numeric();
        const day = month_and_day.day_index;
        const date_string = try std.fmt.allocPrint(
            allocator,
            "{d}{d}{d}",
            .{year, month, day},
        );
        errdefer allocator.free(date_string);

        try output_entries.append(
            allocator,
            .{
                .date_string = date_string,
                .hours_owed = 6,
                .hours_received = 0,
            }
        );
    }
}


fn write_to_output_file(
    io : std.Io,
    allocator : std.mem.Allocator,
    output_entries : *std.ArrayList(LineEntry),
) !void {
    var output_file = std.Io.Dir.createFile(
        .cwd(),
        io,
        "hours.csv",
        .{
            .exclusive = true,
        },
    ) catch |err| {
        if (error.PathAlreadyExists == err) {
            std.log.err("Will not proceed. Existing output exists. Decision has been made to preserve an existing output. Delete or rename old file if you wish to run again.", .{});
            return;
        }
        else {
            std.log.err("Could not create the output file due to error: {any}... aborting\n", .{err});
            return err;
        }
    };
    defer output_file.close(io);
    _ = &allocator;
    _ = &output_entries;
}
