#!/usr/bin/perl
# Personal TestFlight build only (never sent to VideoLAN): switch every build
# configuration whose bundle ID has an installed provisioning profile to
# manual signing with that profile.
#
# usage: patch-signing.pl <project.pbxproj> <bundle prefix> <team id> <map file>
#   map file: one "bundle.id<TAB>Profile Name" per line
use strict;
use warnings;

my ($pbxproj, $prefix, $team, $mapfile) = @ARGV;
die "usage: $0 <project.pbxproj> <bundle prefix> <team id> <map file>\n"
    unless defined $mapfile;

my %profile;
open my $map, '<', $mapfile or die "open $mapfile: $!\n";
while (my $line = <$map>) {
    $line =~ s/\r?\n$//;
    next unless length $line;
    my ($id, $name) = split /\t/, $line, 2;
    die "bad map line: $line\n" unless defined $name && length $name;
    die "profile name with a double quote: $name\n" if $name =~ /"/;
    $profile{$id} = $name;
}
close $map;
die "empty map file\n" unless %profile;

my $src = do { local $/; open my $in, '<:raw', $pbxproj or die "open $pbxproj: $!\n"; <$in> };
my $nl = $src =~ /\r\n/ ? "\r\n" : "\n";

my ($out, $copied, %hits) = ('', 0);
while ($src =~ /buildSettings = \{/g) {
    my $start = pos $src;
    my ($depth, $i) = (1, $start);
    while ($depth && $i < length $src) {
        my $c = substr $src, $i++, 1;
        $depth++ if $c eq '{';
        $depth-- if $c eq '}';
    }
    die "unbalanced buildSettings block at offset $start\n" if $depth;
    my $end = $i - 1;
    my $body = substr $src, $start, $end - $start;

    if ($body =~ /^\s*PRODUCT_BUNDLE_IDENTIFIER = "?([^";]+?)"?;/m) {
        (my $id = $1) =~ s/\$[{(]BUNDLE_IDENTIFIER_PREFIX[})]/$prefix/g;
        if (exists $profile{$id}) {
            my ($indent) = $body =~ /^([ \t]+)\S/m;
            $body =~ s/^[ \t]*"?(?:CODE_SIGN_STYLE|CODE_SIGN_IDENTITY|DEVELOPMENT_TEAM|PROVISIONING_PROFILE_SPECIFIER|PROVISIONING_PROFILE)(?:\[[^\]]*\])?"? = [^;]*;\r?\n//mg;
            my $add = join '', map { "$indent$_;$nl" }
                'CODE_SIGN_STYLE = Manual',
                'CODE_SIGN_IDENTITY = "Apple Distribution"',
                "DEVELOPMENT_TEAM = $team",
                qq{PROVISIONING_PROFILE_SPECIFIER = "$profile{$id}"};
            $body =~ s/^(\r?\n)/$1$add/ or die "unexpected buildSettings layout for $id\n";
            $hits{$id}++;
        }
    }

    $out .= substr($src, $copied, $start - $copied) . $body;
    $copied = $end;
    pos($src) = $end;
}
$out .= substr $src, $copied;

my @missing = grep { !$hits{$_} } sort keys %profile;
die "no build configuration found for: @missing\n" if @missing;

open my $fh, '>:raw', $pbxproj or die "write $pbxproj: $!\n";
print $fh $out;
close $fh;
printf "%-45s %d configuration(s) -> \"%s\"\n", $_, $hits{$_}, $profile{$_} for sort keys %hits;
