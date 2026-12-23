// SYSTEM DEFINE
#define __IO        volatile
#define SYS_ERROR   (-1)
#define SYS_OK      (1)

typedef struct {
    __IO unsigned int DDR; //offset address 00
    __IO unsigned int ODR; //offset address 04
} GPO_typedef;
typedef struct {
    __IO unsigned int DDR;
    __IO unsigned int IDR;
} GPI_typedef;
typedef struct {
    __IO unsigned int DDR; //offset address 00
    __IO unsigned int IDR; //offset address 04
    __IO unsigned int ODR; //offset address 08
} GPIO_typedef;

#define GPO_BASE     (0x20000000u)
#define GPI_BASE     (0x20001000u)
#define GPIO_BASE    (0x20002000u) //hex : 0x20002000, u:unsigned

#define GPOA          ((GPO_typedef *) GPO_BASE)
#define GPIB          ((GPI_typedef *) GPI_BASE)
#define GPIOC         ((GPIO_typedef *) GPIO_BASE)



void delay(int ms);
int GPO_init(GPO_typedef *gpo, unsigned control);
void GPO_write(GPO_typedef *gpo, unsigned wdata);
void GPI_init(GPI_typedef *gpi, unsigned control);
unsigned int GPI_read(GPI_typedef *gpi);
int sys_init(void);
void LED_blink(GPO_typedef *gpo, unsigned blink, int ms);

int main(void) {
    int ret = SYS_ERROR;
    unsigned int read_sw = 0;
    //system init
    ret = sys_init();
    if (ret != SYS_OK) {
        return SYS_ERROR;
    }
        // //gpo ddr : 0xa5 wrtie
        // GPO_write(GPOA, 0xa5);
        // delay(1000);
        // GPO_write(GPOA, 0x00);

    while (1) {
        LED_blink(GPOA, 0xa5, 500);
        //led blink
        //// to read from sw [7:0]
        //read_sw = *gpi_idr;
        //// to write from led [7:0]
        //*gpo_odr = read_sw;
        //delay(500);
        //*gpo_odr = 0x00;
        //delay(500);
        //// loop
    }

    return 0;
}

void delay(int ms) {
    // no op, 100MHz, CPI =4
    int temp = 0;
    for (volatile int i = 0; i< ms*5000; i++){
        temp++;
    }
}
// GPO init
int GPO_init(GPO_typedef *gpo, unsigned control){
    int ret = SYS_ERROR;
    ret = gpo->DDR;
    if(ret != 0x00)
        return SYS_ERROR;
    gpo->DDR = control;
    return SYS_OK;
}

// GPI  port init
void GPI_init(GPI_typedef *gpi, unsigned control){
    gpi->DDR = control;
}
//IO, peripheral system init function
int sys_init(void) {
    int ret = SYS_ERROR;
    ret = GPO_init(GPOA, 0xff);
    return ret;
}

// GPO write
void GPO_write(GPO_typedef *gpo, unsigned wdata){
    gpo->ODR = wdata;
}

//GPI read
unsigned int GPI_read(GPI_typedef *gpi){
    return gpi -> IDR;
}

//LED blink
void LED_blink(GPO_typedef *gpo, unsigned blink, int ms) {

    GPO_write(gpo, blink);
    delay(ms);

    GPO_write(gpo, 0x00);
    delay(ms);
}