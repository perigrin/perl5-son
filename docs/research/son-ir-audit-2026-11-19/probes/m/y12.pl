our $g = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $g, scalar(map { $g++ } 1)); print "$s\n";
