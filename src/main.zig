const std = @import("std");

const LineEntry = struct {
    date_string : []u8,
    hours_owed : u8,
    hours_received : u8,
};

//User Configurable Values
const TIME_ZONE_EPOCH_PADDING : u64 = 18000; //Accounting for local time relative to UTC.
const EPOCH_FOR_STARTING_POINT : u64 = 1767754800; //epoch time for starting point 2026/01/07.
                                                   //used 3am to account for fluctuating daylight
                                                   //savings without having to program it. 
                                                   //THIS IS UTC TIME... NOT NECESSARILY YOUR TIME ZONE
const PERIOD_FOR_ENTRIES : u8 = 6; //This is in days per hour allotment.
const HOURS_PER_PERIOD : u8 = 6; //This is the number of hours that need to be
                                 //allotted per period
//END USER CONFIGURABLE VALUES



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

    try read_adjustments_file(
        init.io,
        init.gpa,
        &entries_for_adjustments,
    );

    try generate_default_output_entries(
        init.io,
        init.gpa,
        &entries_for_output,
    );

    try apply_adjustments(
        init.gpa,
        &entries_for_output,
        &entries_for_adjustments,
    );
    
    try sort_output(&entries_for_output);

    try write_to_output_file(
        init.io,
        &entries_for_output,
    );
}


//******************************************************************************
//* Function:
//*
//* Description:
//******************************************************************************
fn less_than_by_date(_ : void, a : LineEntry, b : LineEntry) bool {
    return std.mem.order(u8, a.date_string, b.date_string) == .lt;
}


//******************************************************************************
//* Function:
//*
//* Description:
//******************************************************************************
fn sort_output(output_entries : *std.ArrayList(LineEntry)) !void {
    std.mem.sort(
        LineEntry,
        output_entries.items,
        {},
        less_than_by_date,
    );
}


//******************************************************************************
//* Function:
//*
//* Description:
//******************************************************************************
fn read_adjustments_file(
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


//******************************************************************************
//* Function:
//*
//* Description:
//******************************************************************************
fn apply_adjustments(
    allocator : std.mem.Allocator,
    output_entries : *std.ArrayList(LineEntry),
    adjustment_entries : *std.ArrayList(LineEntry),
) !void {
    for (adjustment_entries.items) |adjustment_entry| {
        var matched_index : ?usize = null;
        for (output_entries.items, 0..) |output_entry, index| {
            if (std.mem.eql(u8, adjustment_entry.date_string, output_entry.date_string)) {
                matched_index = index;
                break;
            }
        }

        if (matched_index) |index| {
            output_entries.items[index].hours_received += adjustment_entry.hours_received;
        }
        else {
            const allcated_string = try allocator.dupe(u8, adjustment_entry.date_string);
            errdefer allocator.free(allcated_string);
            try output_entries.append(
                allocator,
                .{
                    .date_string = allcated_string,
                    .hours_received = adjustment_entry.hours_received,
                    .hours_owed = adjustment_entry.hours_owed,
                }
            );
        }
    }
}


//******************************************************************************
//* Function:
//*
//* Description:
//******************************************************************************
fn generate_default_output_entries(
    io : std.Io,
    allocator : std.mem.Allocator,
    output_entries : *std.ArrayList(LineEntry),
) !void {
    var day_of_evaluation :u64 = EPOCH_FOR_STARTING_POINT + TIME_ZONE_EPOCH_PADDING;
    const today = std.Io.Clock.now(.real, io).toSeconds();

    while (day_of_evaluation < today) : (day_of_evaluation += (PERIOD_FOR_ENTRIES * SECONDS_PER_DAY)) {
        const epoch_seconds : std.time.epoch.EpochSeconds = .{ .secs = @as(u64, day_of_evaluation) };
        const epoch_day = epoch_seconds.getEpochDay();
        const year_and_day = epoch_day.calculateYearDay();
        const month_and_day = year_and_day.calculateMonthDay();
        const year = year_and_day.year;
        const month = month_and_day.month.numeric();
        const day = month_and_day.day_index + 1;
        const date_string = try std.fmt.allocPrint(
            allocator,
            "{d:0>4}{d:0>2}{d:0>2}",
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


//******************************************************************************
//* Function:
//*
//* Description:
//******************************************************************************
fn write_to_output_file(
    io : std.Io,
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

    var output_writer_buffer : [512]u8 = undefined;
    var output_writer = output_file.writer(io, &output_writer_buffer);
    defer output_writer.interface.flush() catch {};

    try output_writer.interface.print("Date,Hours Owed,Hours Received\n", .{});
    
    //Getting Constants for printing later
    const hours_per_day = @as(f64, HOURS_PER_PERIOD) / PERIOD_FOR_ENTRIES;
    const hours_per_week = 7 * hours_per_day;
    const hours_per_year = 52 * hours_per_week;

    var cumulative_hours_owed : u16 = 0;
    var cumulative_hours_received : u16 = 0;
    for (output_entries.items) |entry| {
        cumulative_hours_owed += entry.hours_owed;
        cumulative_hours_received += entry.hours_received;
    }
    
    const hours_missed = blk: {
        if (cumulative_hours_received >= cumulative_hours_owed) {
            break :blk 0;
        }
        else {
            break :blk cumulative_hours_owed - cumulative_hours_received;
        }
    };
    const days_missed = @as(f64, hours_missed) / 24;


    for (output_entries.items, 1..) |entry, line_number| {
        try output_writer.interface.print("{s},{d},{d}", .{ entry.date_string, entry.hours_owed, entry.hours_received });

        switch (line_number) {
            1 => try output_writer.interface.print(",,Hours per week,{d},,Hours Missed,{d}\n", .{ hours_per_week, hours_missed }),
            2 => try output_writer.interface.print(",,Hours per Year,{d},,Days Missed,{d}\n", .{ hours_per_year, days_missed }),
            3 => try output_writer.interface.print(",,Hours per Day,{d}\n", .{ hours_per_day }),
            4 => try output_writer.interface.print(",,Days Missed,{d}\n", .{ days_missed }),
            else => try output_writer.interface.print("\n", .{}),
        }
    }
}
