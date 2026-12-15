our $g = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $g, scalar(grep { $_ } ($g = 5))); print "$s\n";
