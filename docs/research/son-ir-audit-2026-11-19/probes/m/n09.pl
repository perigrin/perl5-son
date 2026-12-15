our $g = $ENV{CHALK_NO_SUCH} // 1; *h = \$g; our $h; my $s = sprintf("%s %s", $g, ($h = 7)); print "$s\n";
