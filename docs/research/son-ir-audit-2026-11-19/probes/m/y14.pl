our $g = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $g, (sort { $g++; $a <=> $b } 2, 1)[0]); print "$s\n";
