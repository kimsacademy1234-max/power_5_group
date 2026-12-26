// RAM : base address 0x1000_0000
// GPO : base address 0x2000_0000
// GPI : base address 0x2000_1000
// GPIO : base address 0x2000_2000

/*-----------------------------------------------*/
/*                system define                  */
/*-----------------------------------------------*/
#define __IO         volatile
#define SYS_ERROR    (-1)
#define SYS_OK       (1)

typedef struct {
    __IO unsigned int DDR;
    __IO unsigned int ODR;
} GPO_typedef;

typedef struct {
    __IO unsigned int DDR;
    __IO unsigned int IDR;
} GPI_typedef;

typedef struct {
    __IO unsigned int DDR;  // offset address 00
    __IO unsigned int IDR;  // offset address 04
    __IO unsigned int ODR;  // offset address 08
} GPIO_typedef;

typedef struct {
    __IO unsigned int CTR;  // offset address 00
    __IO unsigned int ODR;  // offset address 04
} FND_typedef;

typedef struct{
    __IO unsigned int STS;  // offset address 00, stuts
    __IO unsigned int TXD;  // offset address 04, tx
    __IO unsigned int RXD;  // offset address 08, rx
    __IO unsigned int BRD;  // offset address 0C, baudrate
} UART_typedef;

/*-----------------------------------------------*/
/*           Peripheral Base Address             */
/*-----------------------------------------------*/

#define GPO_BASE     (0x20000000u)
#define GPI_BASE     (0x20001000u)
#define GPIO_BASE    (0x20002000u)  // hex : 0x20002000, u : unsigned
#define FND_BASE     (0X20003000U)
#define UART_BASE    (0X20004000U)

#define GPOA         (GPO_typedef *) GPO_BASE 
#define GPIB         (GPI_typedef *) GPI_BASE
#define GPIOC        (GPIO_typedef *) GPIO_BASE
#define FND          (FND_typedef *) FND_BASE
#define UART         (UART_typedef *) UART_BASE

/*-----------------------------------------------*/
/*                 Bit Definition                */
/*-----------------------------------------------*/

#define BIT0    (1u)
#define BIT1    (1u<<1)
#define BIT2    (1u<<2)
#define BIT3    (1u<<3)
#define BIT4    (1u<<4)
#define BIT5    (1u<<5)
#define BIT6    (1u<<6)
#define BIT7    (1u<<7)

#define BAUD(b) (100000000u / ((b) * 16u))

#define TX_EMPTY    (1u)
#define TX_FULL     (1u<<1)
#define RX_EMPTY    (1u<<2)
#define RX_FULL     (1u<<3)

#define LED_BLINK      (1)
#define FND_DISPLAY    (2)
#define UART_LOOPBACK  (3)
#define led_uart       (4)

void delay(int ms);
int sys_init(void);

/*-------------------- GPO ----------------------*/
int GPO_init(GPO_typedef *gpo, unsigned int control);
void GPO_write(GPO_typedef *gpo, unsigned int wdata);

/*-------------------- GPI ----------------------*/
void GPI_init(GPI_typedef *gpi, unsigned int control);
unsigned int GPI_read(GPI_typedef *gpi);

/*-------------------- FND ----------------------*/
void FND_init(FND_typedef *fnd, unsigned int enable);
void FND_write(FND_typedef *fnd, unsigned int wdata);

/*-------------------- UART ---------------------*/
unsigned int UART_stuts(UART_typedef *uart);
void UART_putc(UART_typedef *uart, unsigned int wdata);
unsigned int UART_getc(UART_typedef *uart);
void UART_baud(UART_typedef *uart, unsigned int baudrate);

/*-----------------  application  ---------------*/

void app_led_blink(unsigned int blink_time);
void app_fnd_display(unsigned int coutner);
int app_uart_ascii_decoder(unsigned int ascii);
void app_uart_loopback(void);

int main(void) {
    int ret = SYS_ERROR;
    int tick_count = 0;
    int app_sel = led_uart;

    //uart
    unsigned int ascii; 
    int data;

    // system init
    ret = sys_init();
    if(ret != SYS_OK){
        return SYS_ERROR;
    }

    // GPO
    GPO_write(GPOA, 0xa5);
    delay(1000);
    GPO_write(GPOA, 0x00);

    FND_write(FND, 9999);

    while(1){
        switch(app_sel){
            case LED_BLINK:
                // LED blink
                app_led_blink(500);
                break;
            case FND_DISPLAY:
                // FND 10000 counter
                app_fnd_display(tick_count);
                tick_count++;
                if(tick_count == 10000){
                    tick_count = 0;
                }
                break;
            case UART_LOOPBACK:
                app_uart_loopback();
                break;
            case led_uart:
                app_led_blink(500);
                while(!(UART_stuts(UART) & RX_EMPTY)){
                    app_uart_loopback();
                }
                break;
            default:
                break;
        }
    }

    return 0;
}


void delay(int ms) {
    // no op, 100MHz, CPI = 4
    int temp = 0;
    for (volatile int i = 0; i < ms*5000; i++) {
        temp++;
    }
}

/*-----------------------------------------------*/
/*              application layer                */
/*-----------------------------------------------*/

// blink time : msec

/*--------------  app_led_blink  ----------------*/

void app_led_blink(unsigned int blink_time){
    // to read from sw [7:0]
    unsigned int read_sw = 0;

    read_sw = GPI_read(GPIB);
    // to write from led [7:0]
    GPO_write(GPOA,read_sw);
    delay(blink_time);
    GPO_write(GPOA,0x00);
    delay(blink_time);
}

// fnd 10000 counter
void app_fnd_display(unsigned int counter){
    FND_write(FND, counter);
}

// uart 

//  A = 10 ~  , a = 36 ~
// RX : ASCII -> Number
int app_uart_ascii_decoder(unsigned int ascii){
    if(ascii >= '0' && ascii <= '9'){
        FND_write(FND, ascii - 0x30);
        return ascii - 0x30;
    }
    else if(ascii >= 'A' && ascii <= 'Z'){
        FND_write(FND, ascii - 0x41 + 10);
        return ascii - 0x41 + 10;
    }
    else if(ascii >= 'a' && ascii <= 'z'){
        FND_write(FND, ascii - 0x61 + 36);
        return ascii - 0x61 + 36;
    }
    return SYS_ERROR;
}

/*   A,a = 10 ~ 
int app_uart_ascii_decoder(unsigned int ascii){
    if(ascii >= '0' && ascii <= '9'){
        FND_write(FND, ascii - 0x30);
        return ascii - 0x30;
    }
    else if(ascii >= 'A' && ascii <= 'Z'){
        FND_write(FND, ascii - 0x41 + 10);
        return ascii - 0x41 + 10;
    }
    else if(ascii >= 'a' && ascii <= 'z'){
        FND_write(FND, ascii - 0x61 + 10);
        return ascii - 0x61 + 10;
    }
    return SYS_ERROR;
}
*/

// uart loop back
void app_uart_loopback(void){
    unsigned int read_uart;
    read_uart = UART_getc(UART);
    app_uart_ascii_decoder(read_uart);
    UART_putc(UART,read_uart);
}

/*-----------------------------------------------*/
/*           hardware abstract  layer            */
/*-----------------------------------------------*/

// IO, peripheral system init function
int sys_init(void) {
    int ret = SYS_ERROR;
    ret = GPO_init(GPOA, 0xff);
    if(ret != SYS_OK) return ret;
    GPI_init(GPIB, 0xff);
    FND_init(FND, 1);  // init enable 1 : display on
    UART_baud(UART, BAUD(9600));
    return ret;
}


/*-------------------- GPO ----------------------*/
// GPO_init
int GPO_init(GPO_typedef *gpo, unsigned int control) {
    int ret = SYS_ERROR;
    ret = gpo->DDR;

    if (ret != 0x00)
        return SYS_ERROR;

    gpo->DDR = control;
    return SYS_OK;
}

// GPO write
void GPO_write(GPO_typedef *gpo, unsigned int wdata) {
    gpo->ODR = wdata;
}

/*--------------------- GPI ---------------------*/
// GPI port init
void GPI_init(GPI_typedef *gpi, unsigned int control) {
    gpi->DDR = control;
}

// GPI read
unsigned int GPI_read(GPI_typedef *gpi) {
    return gpi->IDR;
}

/*--------------------- FND ---------------------*/

void FND_init(FND_typedef *fnd, unsigned int enable){
    fnd->CTR = enable&(BIT0);
}

void FND_write(FND_typedef *fnd, unsigned int wdata){
    fnd->ODR = wdata;
}

/*-------------------- uart ---------------------*/

unsigned int UART_stuts(UART_typedef *uart){
    return uart->STS;
}


void UART_putc(UART_typedef *uart, unsigned int wdata){
    while((uart->STS&TX_FULL));
    uart->TXD = (unsigned int)wdata;
}

unsigned int UART_getc(UART_typedef *uart){
    while((uart->STS&RX_EMPTY));
    return (unsigned char) uart-> RXD;
}


void UART_baud(UART_typedef *uart, unsigned int baudrate){
    uart->BRD = baudrate;                         
}