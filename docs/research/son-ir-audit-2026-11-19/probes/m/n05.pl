our $g = $ENV{CHALK_NO_SUCH} // 1; my $r = \$g; my $s = sprintf("%s %s", $g, ($$r = 9)); print "$s\n";
