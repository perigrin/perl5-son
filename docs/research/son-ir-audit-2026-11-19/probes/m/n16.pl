our $g = $ENV{CHALK_NO_SUCH} // 1; my $p = pack("A A", $g, $g++); print "$p\n";
