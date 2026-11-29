#!/usr/bin/perl
# Loads Elyxar's Now Playing bridge into perl (an Apple platform binary, which
# MediaRemote still answers on macOS 15.4+) and runs it. See NowPlayingBridge.swift.
use strict;
use warnings;
use DynaLoader;

$| = 1;
my ($library) = @ARGV;
die "usage: bridge.pl <library>\n" unless defined $library && -f $library;
my $handle = DynaLoader::dl_load_file($library, 0)
    or die "bridge: cannot load library: " . DynaLoader::dl_error() . "\n";
my $symbol = DynaLoader::dl_find_symbol($handle, "elyxar_bridge_run")
    or die "bridge: entry point missing: " . DynaLoader::dl_error() . "\n";
DynaLoader::dl_install_xsub("main::elyxar_bridge_run", $symbol);
elyxar_bridge_run();
