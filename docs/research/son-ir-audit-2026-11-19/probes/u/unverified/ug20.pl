use feature 'refaliasing'; no warnings; our $g = 1; my $l = 2; \$g = \$l; $l = 8; print "$g\n";
