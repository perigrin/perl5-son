# Copy, ReadOnly: what a call aliases -- a post-decrement's old value, a copy
# no later store reaches; and perl's immortal yes, read-only.
my $x = 1;
sub c { $x = 9; "c" }
sub g { join(",", map { $_ // "u" } @_) }
print g($x--, c()), "\n";
sub peek { $_[0] ? "yes" : "no" }
print peek(defined $x), "\n";
