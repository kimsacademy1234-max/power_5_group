//RAM : base address 0x1000_0000
//GPO : base address 0x2000_0000
//GPI : base address 0x2000_1000
// GPIO : base address 0x2000_2000

// SYSTEM_DEFINE
#define __IO volatile
#define SYS_ERROR (-1)
#define SYS_OK    (1)

typedef struct {
    __IO unsigned int DDR; // offset address 00
    __IO unsigned int ODR; // offset address 04
} GPO_typedef; 

typedef struct {
    __IO unsigned int DDR; // offset address 00
    __IO unsigned int IDR; // offset address 04
} GPI_typedef; 

typedef struct {
    __IO unsigned int DDR;  //  offset address 00
    __IO unsigned int ODR;  //  offset address 04
    __IO unsigned int IDR;  //  offset address 08
} GPIO_typedef;



#define GPO_BASE     (0x20000000u)
#define GPI_BASE     (0x20001000u)
#define GPIO_BASE    (0x20002000u)  //  u : unsigned                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             


#define GPOA         (GPO_typedef *) GPO_BASE
#define GPIB         (GPI_typedef *) GPI_BASE
#define GPIOC        (GPIO_typedef *) GPIO_BASE


// bit field
#define BIT0         (1u)
#define BIT1         (1u<<1)
#define BIT2         (1u<<2)
#define BIT3         (1u<<3)
#define BIT4         (1u<<4)
#define BIT5         (1u<<5)
#define BIT6         (1u<<6) // 0x01000000
#define BIT7         (1u<<7) // 0x10000000


////////HAL
int GPO_init(GPO_typedef * gpo,unsigned int control);
void GPO_write(GPO_typedef *gpo, unsigned int wdata);
void GPI_init(GPI_typedef * gpi,unsigned int control);
unsigned int GPI_read(GPI_typedef *gpi);
int GPIO_init(GPIO_typedef *gpio, unsigned int control);
void GPIO_write(GPIO_typedef *gpio, unsigned int wdata);
unsigned int GPIO_read(GPIO_typedef *gpio);


//system
int sys_init(void);
void delay(int ms);

void app_led_shift_on(void);
void app_led_toggle (void);

int main(void)
{
    int ret = sys_init();

    if (ret != SYS_OK)
        return -1;

    while (1)
    {
        app_led_shift_on();
        app_led_toggle ();
    }

    return 0;
}

////////////////////////////////////////////
/////////////software abstract layer////////
////////////////////////////////////////////



/////app togle on//////

void app_led_toggle (void){

    unsigned int sw;

    sw = GPIO_read(GPIOC);              //  sw값 읽기
    if (sw == BIT6 )  {                 // GPIO의 두번째 SWITCH만 ON일때
            GPIO_write(GPIOC, 0x0F);
            GPO_write(GPOA, 0xc0);
            delay(1000);
            GPIO_write(GPIOC, 0x00);
            GPO_write(GPOA, 0x3F);
            delay(1000);
            GPO_write(GPOA, 0x00);
        }
    
}

/// app shif on/////
void app_led_shift_on(void){

    unsigned int sw;
    int led_gpio = 0x08;
    int led_gpo = 0x80;

    sw = GPIO_read(GPIOC);              //  sw값 읽기
    if (sw == BIT7 )  {                 // GPIO의 첫번째 SWITCH만 ON일때
        for (int i=0; i<4; i++){
            GPIO_write(GPIOC, led_gpio);
            delay(1000);
            led_gpio = led_gpio>>1;
        }

        GPIO_write(GPIOC,0x00);

        for(int i=0;i<8; i++){
            GPO_write(GPOA, led_gpo);
            delay(1000);
            led_gpo=led_gpo>>1;
        }

        GPO_write(GPOA,0x00);
    }
}

/////////delay
void delay(int ms){
    //no op, 100MHz, CPI =4
    for (volatile int i = 0; i< ms*5000; i ++);
}

//////////////////////////////////////////////
///////// hardware abstract layer ////////////
//////////////////////////////////////////////

//IO, periphral system init function
int sys_init(void){
    int ret = SYS_ERROR;

    ret = GPO_init(GPOA, 0xff);
    if(!ret) return ret;

    GPI_init(GPIB,0xff);
    ret = GPIO_init(GPIOC, 0x0F); // 입력 초기화
    if (ret != SYS_OK)
    return SYS_ERROR;

    return ret;
}

//GPO_init
int GPO_init(GPO_typedef * gpo,unsigned int control){
    int ret = false;
    ret = gpo -> DDR;
    if (ret !=0x00)
        return SYS_ERROR;
    gpo -> DDR = control;
    return SYS_OK;
}

//GPI port init
void GPI_init(GPI_typedef *gpi , unsigned int control){
    gpi->DDR = control; // 간접참조 (->)
}

//GPO write 
void GPO_write(GPO_typedef *gpo, unsigned int wdata){
    gpo->ODR = wdata;
}

//GPI read
unsigned int GPI_read(GPI_typedef *gpi){
    return gpi->IDR;
}

// GPIO init
int GPIO_init(GPIO_typedef *gpio, unsigned int control)
{
    gpio->DDR = control;
    return SYS_OK;
}

// GPIO output
void GPIO_write(GPIO_typedef *gpio, unsigned int wdata)
{
    gpio->ODR = wdata & 0x0F;
}

// GPIO input
unsigned int GPIO_read(GPIO_typedef *gpio)
{
    return gpio->IDR;
}

