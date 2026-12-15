package P; our $g = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $g, $g++); print "$s\n";
