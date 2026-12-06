# Lvalue: substr or $#a as a foreach item is perl's magic lvalue, so a
# write through $_ goes back into the string or the array's length.
my $s = "abc";
$_ .= "!" for substr($s, 0, 1);
print "$s\n";
my @a = (1, 2, 3);
$_ = 0 for $#a;
print scalar(@a), "\n";
