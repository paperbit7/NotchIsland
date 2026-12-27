use strict;
use warnings;
use DynaLoader;

my $path = shift or die "usage: bridge.pl <dylib>\n";
my $lib = DynaLoader::dl_load_file($path, 0) or die DynaLoader::dl_error();
my $sym = DynaLoader::dl_find_symbol($lib, "media_bridge_run") or die "symbol missing\n";
DynaLoader::dl_install_xsub("main::media_bridge_run", $sym);
main::media_bridge_run();
