int main(void) {
    volatile unsigned a = 0;
    while (1) {
        a = a + 1;
    }
    return 0;
}
